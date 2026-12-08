defmodule Glimpse.Kinds do
  @moduledoc """
  The registry of glimpse kinds. Defaults to every kind in this repo; the
  `:kinds` application env overrides it (tests add a fake kind).
  """

  @default [Glimpse.Kinds.Image]

  @doc "All glimpse modules, in the order they are listed."
  @spec all() :: [module()]
  def all, do: Application.get_env(:glimpse, :kinds, @default)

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
