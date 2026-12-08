defmodule ClaudeDisplay do
  @moduledoc """
  Display tools Claude can call: native windows that show things to the user,
  opened, listed and closed through the `claude-display` command.

  The pieces, from the outside in:

    * `ClaudeDisplay.CLI`: the `claude-display` command (thin client).
    * `ClaudeDisplay.Client` and `ClaudeDisplay.SocketServer`: JSON lines over
      a Unix socket, `ClaudeDisplay.Protocol` defines the requests.
    * `ClaudeDisplay.Windows`: open/list/close, one `ClaudeDisplay.Window`
      process per window.
    * `ClaudeDisplay.Display`: the behaviour each display kind implements, with
      a native helper per kind (`native/`).
  """
end
