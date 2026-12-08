defmodule ClaudeDisplay.Protocol do
  @moduledoc """
  The daemon's request protocol: one JSON object per line in, one per line out.

  Requests (`"op"` selects the operation):

      {"op": "ping"}
      {"op": "kinds"}
      {"op": "open", "kind": "image", "params": {"path": "/abs/a.png", "width": 400}}
      {"op": "list"}
      {"op": "close", "id": "image-7"}
      {"op": "close_all"}

  Responses are `{"ok": true, "result": ...}` or `{"ok": false, "error": "..."}`.
  Results: ping `{"pong": true}`; kinds `[{"kind", "args"}]`; open a window
  info; list a list of window infos; close `{"closed": id}`; close_all
  `{"closed": count}`.
  """

  @doc "Handles one request line and returns the response line, ending in a newline."
  @spec handle_line(binary()) :: binary()
  def handle_line(_line), do: raise("not implemented")
end
