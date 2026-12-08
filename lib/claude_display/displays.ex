defmodule ClaudeDisplay.Displays do
  @moduledoc """
  The registry of display kinds. Defaults to every kind in this repo; the
  `:displays` application env overrides it (tests add a fake kind).
  """

  @default [ClaudeDisplay.Displays.Image]

  @doc "All display modules, in the order they are listed."
  @spec all() :: [module()]
  def all, do: Application.get_env(:claude_display, :displays, @default)

  @doc "The module for `kind`, or an error naming the known kinds."
  @spec fetch(String.t()) :: {:ok, module()} | {:error, String.t()}
  def fetch(kind) do
    case Enum.find(all(), &(&1.kind() == kind)) do
      nil ->
        {:error,
         "unknown display kind #{inspect(kind)} (known: #{Enum.map_join(all(), ", ", & &1.kind())})"}

      module ->
        {:ok, module}
    end
  end
end
