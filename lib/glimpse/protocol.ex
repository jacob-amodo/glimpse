defmodule Glimpse.Protocol do
  @moduledoc """
  The daemon's request protocol: one JSON object per line in, one per line out.

  Requests (`"op"` selects the operation):

      {"op": "ping"}
      {"op": "open", "kind": "image", "params": {"path": "/abs/a.png", "width": 400}}
      {"op": "list"}
      {"op": "act", "id": "transcript-3", "action": "goto", "params": {"fraction": 0.5}}
      {"op": "close", "id": "image-7"}
      {"op": "close_all"}

  Responses are `{"ok": true, "result": ...}` or `{"ok": false, "error": "..."}`.
  Results: ping `{"pong": true}`; open a window info; list a list of window infos; act the action's result; close `{"closed": id}`; close_all
  `{"closed": count}`.
  """

  require Logger

  alias Glimpse.Windows

  @doc "Handles one request line and returns the response line, ending in a newline."
  @spec handle_line(binary()) :: nonempty_binary()
  def handle_line(line) do
    response =
      case JSON.decode(String.trim(line)) do
        {:ok, %{} = request} -> safe_dispatch(request)
        {:ok, _other} -> {:error, "request must be a JSON object"}
        {:error, _reason} -> {:error, "request is not valid JSON"}
      end

    encode(response) <> "\n"
  end

  defp safe_dispatch(request) do
    dispatch(request)
  rescue
    exception ->
      Logger.error(Exception.format(:error, exception, __STACKTRACE__))
      {:error, "internal error: #{Exception.message(exception)}"}
  end

  defp dispatch(%{"op" => "ping"}), do: {:ok, %{pong: true}}

  defp dispatch(%{"op" => "open", "kind" => kind} = request) when is_binary(kind) do
    case Map.get(request, "params", %{}) do
      %{} = params -> Windows.open(kind, params)
      _other -> {:error, "open: params must be an object"}
    end
  end

  defp dispatch(%{"op" => "list"}), do: {:ok, Windows.list()}

  defp dispatch(%{"op" => "act", "id" => id, "action" => action} = request)
       when is_binary(id) and is_binary(action) do
    case Map.get(request, "params", %{}) do
      %{} = params -> Windows.act(id, action, params)
      _other -> {:error, "act: params must be an object"}
    end
  end

  defp dispatch(%{"op" => "close", "id" => id}) when is_binary(id) do
    with :ok <- Windows.close(id), do: {:ok, %{closed: id}}
  end

  defp dispatch(%{"op" => "close_all"}), do: {:ok, %{closed: Windows.close_all()}}

  defp dispatch(%{"op" => "act"}), do: {:error, "act: missing or invalid id or action"}

  defp dispatch(%{"op" => op}) when op in ["open", "close"],
    do: {:error, "#{op}: missing or invalid #{if op == "open", do: "kind", else: "id"}"}

  defp dispatch(%{"op" => op}), do: {:error, "unknown op #{inspect(op)}"}
  defp dispatch(_request), do: {:error, "request has no \"op\""}

  defp encode({:ok, result}), do: JSON.encode!(%{ok: true, result: result})
  defp encode({:error, message}), do: JSON.encode!(%{ok: false, error: message})
end
