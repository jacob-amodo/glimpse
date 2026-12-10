defmodule Glimpse.Application do
  @moduledoc false

  use Application

  alias Glimpse.{Paths, SocketServer}

  @impl true
  def start(_type, _args) do
    children =
      [
        {Registry, keys: :unique, name: Glimpse.WindowRegistry},
        Glimpse.Inbox,
        {DynamicSupervisor, strategy: :one_for_one, name: Glimpse.WindowSupervisor},
        {Task.Supervisor, name: Glimpse.ConnectionSupervisor},
        Glimpse.Google.Token
      ] ++ server()

    Supervisor.start_link(children, strategy: :one_for_one, name: Glimpse.Supervisor)
  end

  # The daemon listens unless configured not to (tests start their own servers).
  defp server do
    if Application.get_env(:glimpse, :start_server, true),
      do: [{SocketServer, Paths.socket()}, {Glimpse.Google.DriveProxy, []}],
      else: []
  end
end
