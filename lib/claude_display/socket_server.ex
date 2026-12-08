defmodule ClaudeDisplay.SocketServer do
  @moduledoc """
  Listens on the daemon's Unix socket and answers `ClaudeDisplay.Protocol`
  requests. Each connection may send any number of requests. The socket's
  directory is created with mode 0700, so only this user can connect.

  Refuses to start if another daemon already answers on the socket; removes a
  stale socket file otherwise.
  """

  use GenServer

  @doc "Starts listening on `socket_path`."
  @spec start_link(String.t()) :: GenServer.on_start()
  def start_link(socket_path), do: GenServer.start_link(__MODULE__, socket_path)

  @impl true
  def init(_socket_path), do: raise("not implemented")
end
