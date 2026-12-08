defmodule ClaudeDisplay.SocketServer do
  @moduledoc """
  Listens on the daemon's Unix socket and answers `ClaudeDisplay.Protocol`
  requests. Each connection may send any number of requests. The socket's
  directory is created with mode 0700, so only this user can connect.

  Refuses to start if another daemon already answers on the socket; removes a
  stale socket file otherwise.
  """

  use GenServer

  require Logger

  alias ClaudeDisplay.Protocol

  @buffer_bytes 4_194_304

  @doc "Starts listening on `socket_path`."
  @spec start_link(String.t()) :: GenServer.on_start()
  def start_link(socket_path), do: GenServer.start_link(__MODULE__, socket_path)

  @impl true
  def init(path) do
    Process.flag(:trap_exit, true)
    dir = Path.dirname(path)
    File.mkdir_p!(dir)
    File.chmod!(dir, 0o700)

    if answers?(path) do
      {:stop, {:shutdown, "another daemon is already listening on #{path}"}}
    else
      _ = File.rm(path)
      listen(path)
    end
  end

  @impl true
  def handle_info({:EXIT, acceptor, reason}, %{acceptor: acceptor} = state),
    do: {:stop, reason, state}

  def handle_info({:EXIT, _pid, _reason}, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    :gen_tcp.close(state.listen)
    _ = File.rm(state.path)
    :ok
  end

  defp listen(path) do
    options = [
      :binary,
      ifaddr: {:local, path},
      packet: :line,
      active: false,
      buffer: @buffer_bytes
    ]

    case :gen_tcp.listen(0, options) do
      {:ok, listen} ->
        Logger.info("claude_display listening on #{path}")
        acceptor = spawn_link(fn -> accept_loop(listen) end)
        {:ok, %{listen: listen, path: path, acceptor: acceptor}}

      {:error, reason} ->
        {:stop, {:shutdown, "cannot listen on #{path}: #{inspect(reason)}"}}
    end
  end

  defp answers?(path) do
    case :gen_tcp.connect({:local, path}, 0, [:binary, active: false], 500) do
      {:ok, socket} ->
        :gen_tcp.close(socket)
        true

      {:error, _reason} ->
        false
    end
  end

  defp accept_loop(listen) do
    case :gen_tcp.accept(listen) do
      {:ok, socket} ->
        {:ok, pid} =
          Task.Supervisor.start_child(ClaudeDisplay.ConnectionSupervisor, fn ->
            receive do
              :socket_handed_over -> serve(socket)
            end
          end)

        :ok = :gen_tcp.controlling_process(socket, pid)
        send(pid, :socket_handed_over)
        accept_loop(listen)

      {:error, :closed} ->
        :ok
    end
  end

  defp serve(socket) do
    case :gen_tcp.recv(socket, 0) do
      {:ok, line} ->
        :ok = :gen_tcp.send(socket, Protocol.handle_line(line))
        serve(socket)

      {:error, _closed} ->
        :gen_tcp.close(socket)
    end
  end
end
