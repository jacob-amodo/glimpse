defmodule ClaudeDisplay.Window do
  @moduledoc """
  One open window: a process that owns the native helper through a port.

  The process lives exactly as long as the window. It stops normally when the
  helper exits (for example the user chose Close from the right-click menu),
  and the helper sees end of stdin and exits if this process dies. While open,
  it is registered in `ClaudeDisplay.WindowRegistry` under its id, with its
  `t:info/0` as the value.
  """

  use GenServer

  @typedoc "What `list` and `open` report about a window."
  @type info :: %{
          id: String.t(),
          kind: String.t(),
          title: String.t() | nil,
          frame: %{optional(String.t()) => number()},
          opened_at: String.t()
        }

  @typedoc "Start argument: id, display module, validated window options and content."
  @type start_arg ::
          {id :: String.t(), display :: module(), ClaudeDisplay.WindowOptions.t(),
           content :: map()}

  @doc """
  Starts the helper and blocks until it reports `ready`. Fails with
  `{:error, message}` if the helper reports an error, exits, is missing, or is
  not ready within the `:ready_timeout_ms` application env (default 5000).
  """
  @spec start_link(start_arg()) :: GenServer.on_start()
  def start_link(arg), do: GenServer.start_link(__MODULE__, arg)

  @doc """
  Closes the window and waits for the helper to exit. Kills the helper if it
  has not exited within `:close_timeout_ms` (default 2000).
  """
  @spec close(pid()) :: :ok
  def close(_pid), do: raise("not implemented")

  @impl true
  def init(_arg), do: raise("not implemented")
end
