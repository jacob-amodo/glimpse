defmodule ClaudeDisplay.Client do
  @moduledoc "Sends one request to the running daemon over its Unix socket."

  @doc """
  Sends `request` (a map encodable as JSON) and returns the decoded result.
  Waits up to 10 s. A missing daemon gives an error saying how to start it.
  """
  @spec request(map(), String.t()) :: {:ok, term()} | {:error, String.t()}
  def request(_request, _socket_path), do: raise("not implemented")
end
