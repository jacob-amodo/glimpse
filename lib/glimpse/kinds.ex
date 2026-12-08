defmodule Glimpse.Kinds do
  @moduledoc """
  The registry of glimpses: every module in the `:glimpse` application that
  declares `@behaviour Glimpse`, so a new glimpse needs no registration. The
  `:kinds` application env overrides the list.
  """

  @name_format ~r/^[a-z][a-z0-9-]*$/
  @tag_format ~r/^[a-z0-9]+$/

  @doc "All glimpse modules, sorted by name."
  @spec all() :: [module()]
  def all do
    case Application.get_env(:glimpse, :kinds) do
      nil -> discover()
      modules -> modules
    end
  end

  @doc "The module for the glimpse called `name`, or an error naming the known ones."
  @spec fetch(String.t()) :: {:ok, module()} | {:error, String.t()}
  def fetch(name) do
    case Enum.find(all(), &(&1.name() == name)) do
      nil ->
        {:error,
         "unknown glimpse #{inspect(name)} (known: #{Enum.map_join(all(), ", ", & &1.name())})"}

      module ->
        {:ok, module}
    end
  end

  @doc """
  Checks a glimpse's metadata against the `Glimpse` contract: name format,
  a non-blank description, and at least one tag, each a unique lowercase word.
  """
  @spec check(module()) :: :ok | {:error, String.t()}
  def check(glimpse) do
    with :ok <- check_name(glimpse),
         :ok <- check_description(glimpse) do
      check_tags(glimpse)
    end
  end

  defp check_name(glimpse) do
    name = glimpse.name()

    if is_binary(name) and name =~ @name_format,
      do: :ok,
      else:
        {:error, "#{inspect(glimpse)}: name #{inspect(name)} must match #{inspect(@name_format)}"}
  end

  defp check_description(glimpse) do
    description = glimpse.description()

    if is_binary(description) and String.trim(description) != "",
      do: :ok,
      else: {:error, "#{glimpse.name()}: description must not be blank"}
  end

  defp check_tags(glimpse) do
    tags = glimpse.tags()

    cond do
      not is_list(tags) or tags == [] ->
        {:error, "#{glimpse.name()}: tags must be a non-empty list"}

      bad = Enum.find(tags, &(not (is_binary(&1) and &1 =~ @tag_format))) ->
        {:error, "#{glimpse.name()}: tag #{inspect(bad)} must be one lowercase word"}

      tags != Enum.uniq(tags) ->
        {:error, "#{glimpse.name()}: duplicate tags #{inspect(tags -- Enum.uniq(tags))}"}

      true ->
        :ok
    end
  end

  # The escript does not start the application, so load its .app to list modules.
  defp discover do
    _ = Application.load(:glimpse)

    {:ok, modules} = :application.get_key(:glimpse, :modules)

    modules
    |> Enum.filter(&glimpse?/1)
    |> Enum.sort_by(& &1.name())
  end

  defp glimpse?(module) do
    Code.ensure_loaded?(module) and
      Glimpse in List.flatten(Keyword.get_values(module.module_info(:attributes), :behaviour))
  end
end
