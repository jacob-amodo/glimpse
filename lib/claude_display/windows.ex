defmodule ClaudeDisplay.Windows do
  @moduledoc """
  The window manager API used by the daemon: open, list and close windows.
  Windows run under `ClaudeDisplay.WindowSupervisor` and are found through
  `ClaudeDisplay.WindowRegistry`.
  """

  alias ClaudeDisplay.Window

  @doc """
  Validates `params` (window options plus the kind's content parameters, string
  keys) and opens a window. Returns once the window is on screen. Ids look like
  `"image-7"` and are unique for the daemon's lifetime.
  """
  @spec open(String.t(), map()) :: {:ok, Window.info()} | {:error, String.t()}
  def open(_kind, _params), do: raise("not implemented")

  @doc "Open windows, oldest first."
  @spec list() :: [Window.info()]
  def list, do: raise("not implemented")

  @doc "Closes window `id`."
  @spec close(String.t()) :: :ok | {:error, String.t()}
  def close(_id), do: raise("not implemented")

  @doc "Closes every window and returns how many were open."
  @spec close_all() :: non_neg_integer()
  def close_all, do: raise("not implemented")
end
