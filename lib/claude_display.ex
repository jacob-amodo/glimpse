defmodule ClaudeDisplay do
  @moduledoc """
  Glimpses Claude can open: native windows that show things to the user,
  opened, listed and closed through the `claude-display` command.

  The pieces, from the outside in:

    * `ClaudeDisplay.CLI`: the `claude-display` command (thin client).
    * `ClaudeDisplay.Client` and `ClaudeDisplay.SocketServer`: JSON lines over
      a Unix socket, `ClaudeDisplay.Protocol` defines the requests.
    * `ClaudeDisplay.Windows`: open/list/close, one `ClaudeDisplay.Window`
      process per window.
    * `ClaudeDisplay.Glimpse`: the behaviour each glimpse implements, with
      a native helper per kind (`native/`).
  """
end
