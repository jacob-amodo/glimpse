defmodule ClaudeDisplay.Glimpses do
  @moduledoc """
  The registry of glimpses. Defaults to every kind in this repo; the
  `:glimpses` application env overrides it (tests add a fake kind).
  """

  @default [ClaudeDisplay.Glimpses.Image]

  @doc "All glimpse modules, in the order they are listed."
  @spec all() :: [module()]
  def all, do: Application.get_env(:claude_display, :glimpses, @default)

  @doc "The module for `kind`, or an error naming the known kinds."
  @spec fetch(String.t()) :: {:ok, module()} | {:error, String.t()}
  def fetch(kind) do
    case Enum.find(all(), &(&1.kind() == kind)) do
      nil ->
        {:error,
         "unknown glimpse #{inspect(kind)} (known: #{Enum.map_join(all(), ", ", & &1.kind())})"}

      module ->
        {:ok, module}
    end
  end
end
