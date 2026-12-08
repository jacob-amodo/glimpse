defmodule ClaudeDisplay.Application do
  @moduledoc false

  use Application

  alias ClaudeDisplay.{Paths, SocketServer}

  @impl true
  def start(_type, _args) do
    children =
      [
        {Registry, keys: :unique, name: ClaudeDisplay.WindowRegistry},
        {DynamicSupervisor, strategy: :one_for_one, name: ClaudeDisplay.WindowSupervisor},
        {Task.Supervisor, name: ClaudeDisplay.ConnectionSupervisor}
      ] ++ server()

    Supervisor.start_link(children, strategy: :one_for_one, name: ClaudeDisplay.Supervisor)
  end

  # The daemon listens unless configured not to (tests start their own server).
  defp server do
    if Application.get_env(:claude_display, :start_server, true),
      do: [{SocketServer, Paths.socket()}],
      else: []
  end
end
