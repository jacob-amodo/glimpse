defmodule Glimpse.Google.DriveProxy do
  @moduledoc """
  A loopback HTTP server in the daemon that streams Drive files to the
  helpers, so a video plays while it downloads, at any size.

  `GET` or `HEAD /<secret>/<file id>` is forwarded to the Drive API with a
  current access token (`Glimpse.Google.Token`) and the client's `Range`
  header. Status, type, length and range come back; the body is relayed
  chunk by chunk, each read from Google only once the previous one is sent,
  so a paused or cancelled player holds no more than a chunk in memory.

  It listens on 127.0.0.1 only. The secret, new each time the server starts,
  keeps other local processes from reading Drive through it. Helpers get
  URLs from `url/1`; the token itself never leaves the daemon.
  """

  use GenServer

  require Logger

  alias Glimpse.Google.{Drive, OAuth, Token}
  alias Glimpse.Http

  @idle_timeout_ms 120_000
  @upstream_timeout_ms 60_000
  @file_id ~r/\A[A-Za-z0-9_-]+\z/
  @forwarded ~w(content-type content-length content-range accept-ranges etag last-modified)
  @reasons %{
    200 => "OK",
    206 => "Partial Content",
    401 => "Unauthorized",
    403 => "Forbidden",
    404 => "Not Found",
    405 => "Method Not Allowed",
    416 => "Range Not Satisfiable",
    502 => "Bad Gateway",
    504 => "Gateway Timeout"
  }

  @doc """
  Starts the server on 127.0.0.1. Options: `:port` (default 0, any free
  port). Connections run under `Glimpse.ConnectionSupervisor`.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "The local URL that streams Drive file `id`. Needs the server running."
  @spec url(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def url(id) do
    cond do
      not (id =~ @file_id) -> {:error, "not a Google Drive file id: #{inspect(id)}"}
      Process.whereis(__MODULE__) -> {:ok, GenServer.call(__MODULE__, {:url, id})}
      true -> {:error, "the Google Drive proxy is not running (it runs in the daemon)"}
    end
  end

  @impl true
  def init(opts) do
    {:ok, listen} =
      :gen_tcp.listen(Keyword.get(opts, :port, 0), [
        :binary,
        packet: :http_bin,
        active: false,
        reuseaddr: true,
        ip: {127, 0, 0, 1}
      ])

    {:ok, port} = :inet.port(listen)
    secret = OAuth.random_string(24)
    # Ends when the listen socket closes with this process.
    spawn_link(fn -> accept(listen, secret) end)
    {:ok, %{port: port, secret: secret}}
  end

  @impl true
  def handle_call({:url, id}, _from, state),
    do: {:reply, "http://127.0.0.1:#{state.port}/#{state.secret}/#{id}", state}

  defp accept(listen, secret) do
    case :gen_tcp.accept(listen) do
      {:ok, socket} ->
        {:ok, pid} =
          Task.Supervisor.start_child(Glimpse.ConnectionSupervisor, fn ->
            receive do
              :go -> serve(socket, secret)
            end
          end)

        :ok = :gen_tcp.controlling_process(socket, pid)
        send(pid, :go)
        accept(listen, secret)

      {:error, :closed} ->
        :ok
    end
  end

  # One connection: requests one after another while the client keeps it open.
  defp serve(socket, secret) do
    with {:ok, method, path, headers} <- read_request(socket),
         :keep_alive <- handle(socket, method, path, headers, secret) do
      serve(socket, secret)
    else
      _closed -> :gen_tcp.close(socket)
    end
  end

  defp read_request(socket) do
    :ok = :inet.setopts(socket, packet: :http_bin)

    case :gen_tcp.recv(socket, 0, @idle_timeout_ms) do
      {:ok, {:http_request, method, {:abs_path, path}, _version}} ->
        read_headers(socket, method, path, %{})

      _closed_or_bad ->
        :close
    end
  end

  defp read_headers(socket, method, path, headers) do
    case :gen_tcp.recv(socket, 0, @idle_timeout_ms) do
      {:ok, {:http_header, _number, name, _reserved, value}} ->
        name = name |> to_string() |> String.downcase()
        read_headers(socket, method, path, Map.put(headers, name, value))

      {:ok, :http_eoh} ->
        {:ok, method, path, headers}

      _closed_or_bad ->
        :close
    end
  end

  defp handle(socket, method, path, headers, secret) when method in [:GET, :HEAD] do
    with [^secret, id] <- path |> URI.parse() |> Map.get(:path) |> String.split("/", trim: true),
         true <- id =~ @file_id do
      forward(socket, method, id, headers["range"])
    else
      _other -> respond(socket, 404, [], "")
    end
  end

  defp handle(socket, _method, _path, _headers, _secret) do
    respond(socket, 405, [], "")
    :close
  end

  defp forward(socket, method, id, range) do
    case Token.access_token() do
      {:ok, token} ->
        headers = [
          {"authorization", "Bearer " <> token} | if(range, do: [{"range", range}], else: [])
        ]

        request = {to_charlist(Drive.media_url(id)), Http.to_httpc_headers(headers)}
        :ok = Http.start()

        {:ok, ref} =
          :httpc.request(:get, request, Http.http_options(),
            sync: false,
            stream: {:self, :once},
            body_format: :binary
          )

        relay(socket, method, ref)

      {:error, message} ->
        Logger.warning("drive proxy: #{message}")
        respond(socket, 401, [{"content-type", "text/plain"}], message)
    end
  end

  # Upstream 200 and 206 responses stream; others arrive whole.
  defp relay(socket, method, ref) do
    receive do
      {:http, {^ref, :stream_start, upstream, pid}} ->
        headers = upstream |> Http.from_httpc_headers() |> forwarded()
        status = if List.keymember?(headers, "content-range", 0), do: 206, else: 200
        sized? = List.keymember?(headers, "content-length", 0)

        send_head(
          socket,
          status,
          if(sized?, do: headers, else: [{"connection", "close"} | headers])
        )

        cond do
          method == :HEAD -> cancel(ref)
          sized? -> stream_body(socket, ref, pid)
          true -> with(:keep_alive <- stream_body(socket, ref, pid), do: :close)
        end

      {:http, {^ref, {{_version, status, _reason}, upstream, body}}} ->
        Logger.warning("drive proxy: Google Drive answered #{status}")
        headers = upstream |> Http.from_httpc_headers() |> forwarded()
        respond(socket, status, List.keydelete(headers, "content-length", 0), body)

      {:http, {^ref, {:error, reason}}} ->
        Logger.warning("drive proxy: #{inspect(reason)}")
        respond(socket, 502, [], "")
        :close
    after
      @upstream_timeout_ms ->
        cancel(ref)
        respond(socket, 504, [], "")
        :close
    end
  end

  defp stream_body(socket, ref, pid) do
    :ok = :httpc.stream_next(pid)

    receive do
      {:http, {^ref, :stream, chunk}} ->
        case :gen_tcp.send(socket, chunk) do
          :ok ->
            stream_body(socket, ref, pid)

          {:error, _closed} ->
            cancel(ref)
            :close
        end

      {:http, {^ref, :stream_end, _trailers}} ->
        :keep_alive

      {:http, {^ref, {:error, reason}}} ->
        Logger.warning("drive proxy: stream failed: #{inspect(reason)}")
        :close
    after
      @upstream_timeout_ms ->
        cancel(ref)
        :close
    end
  end

  defp cancel(ref) do
    :httpc.cancel_request(ref)
    :keep_alive
  end

  defp forwarded(headers), do: Enum.filter(headers, fn {name, _value} -> name in @forwarded end)

  defp respond(socket, status, headers, body) do
    send_head(socket, status, [{"content-length", Integer.to_string(byte_size(body))} | headers])
    _sent = :gen_tcp.send(socket, body)
    :keep_alive
  end

  defp send_head(socket, status, headers) do
    :ok = :inet.setopts(socket, packet: :raw)
    lines = Enum.map(headers, fn {name, value} -> [name, ": ", value, "\r\n"] end)
    reason = Map.get(@reasons, status, "Status")
    _sent = :gen_tcp.send(socket, ["HTTP/1.1 #{status} #{reason}\r\n", lines, "\r\n"])
    :ok
  end
end
