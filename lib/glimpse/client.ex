defmodule Glimpse.Client do
  @moduledoc "Sends one request to the running daemon over its Unix socket."

  @timeout_ms 10_000
  @buffer_bytes 4_194_304

  @doc """
  Sends `request` (a map encodable as JSON) and returns the decoded result.
  Waits up to `timeout_ms` (default 10 s) for the reply. A missing daemon
  gives an error saying how to start it.
  """
  @spec request(map(), String.t(), pos_integer()) :: {:ok, term()} | {:error, String.t()}
  def request(request, socket_path, timeout_ms \\ @timeout_ms) do
    options = [:binary, packet: :line, active: false, buffer: @buffer_bytes]

    case :gen_tcp.connect({:local, socket_path}, 0, options, @timeout_ms) do
      {:ok, socket} ->
        try do
          exchange(socket, request, timeout_ms)
        after
          :gen_tcp.close(socket)
        end

      {:error, reason} when reason in [:enoent, :econnrefused] ->
        {:error,
         "glimpse daemon is not running (nothing at #{socket_path}). " <>
           "Install it with scripts/install-service.sh, or run `mix run --no-halt` in the repo."}

      {:error, reason} ->
        {:error, "cannot connect to the daemon at #{socket_path}: #{:inet.format_error(reason)}"}
    end
  end

  defp exchange(socket, request, timeout_ms) do
    with :ok <- :gen_tcp.send(socket, JSON.encode!(request) <> "\n"),
         {:ok, line} <- :gen_tcp.recv(socket, 0, timeout_ms),
         {:ok, response} <- JSON.decode(line) do
      case response do
        %{"ok" => true, "result" => result} -> {:ok, result}
        %{"ok" => false, "error" => message} -> {:error, message}
        _other -> {:error, "unexpected reply from the daemon: #{String.trim(line)}"}
      end
    else
      {:error, reason} -> {:error, "talking to the daemon failed: #{inspect(reason)}"}
    end
  end
end
