defmodule Glimpse.Catalog do
  @moduledoc """
  What Claude reads to pick a glimpse: each glimpse's name, description, tags
  and command line, and a word search over them. Built from `Glimpse.Kinds`
  alone, so it needs no daemon.
  """

  alias Glimpse.Kinds

  @typedoc "One glimpse, as `glimpse kinds` and `glimpse find` print it."
  @type entry :: %{
          name: String.t(),
          description: String.t(),
          tags: [String.t()],
          args: [String.t()],
          options: [String.t()],
          usage: String.t(),
          actions: [String.t()]
        }

  # Points per query word, by the best field it matches.
  @name_score 3
  @tag_score 2
  @description_score 1

  # Query words that would match almost every description.
  @filler ~w(the and for with from that this into show shows showing user display window)

  @doc "Every glimpse, sorted by name."
  @spec entries() :: [entry()]
  def entries, do: Enum.map(Kinds.all(), &entry/1)

  @doc """
  Glimpses matching any word of `query`, best match first (ties by name).
  A word matches a name, tag or description word exactly or as its plural.
  Words under three letters and filler words ("show", "the") are ignored;
  a query with no other words is an error.
  """
  @spec find(String.t()) :: {:ok, [entry()]} | {:error, String.t()}
  def find(query) do
    case words(query) do
      [] ->
        {:error, "find needs words describing what to show, e.g. `glimpse find photo`"}

      query_words ->
        {:ok,
         Kinds.all()
         |> Enum.map(&{score(&1, query_words), entry(&1)})
         |> Enum.filter(fn {score, _entry} -> score > 0 end)
         |> Enum.sort_by(fn {score, entry} -> {-score, entry.name} end)
         |> Enum.map(fn {_score, entry} -> entry end)}
    end
  end

  defp entry(glimpse) do
    args = Enum.map(glimpse.cli_args(), fn {name, _type} -> name end)
    switches = glimpse.cli_switches()
    options = Enum.map(switches, fn {key, _type} -> switch(key) end)

    usage =
      Enum.join(
        ["glimpse open", glimpse.name()] ++
          Enum.map(args, &String.upcase/1) ++
          Enum.map(switches, &"[#{switch_usage(&1)}]") ++ ["[window options]"],
        " "
      )

    %{
      name: glimpse.name(),
      description: glimpse.description(),
      tags: glimpse.tags(),
      args: args,
      options: options,
      usage: usage,
      actions: Enum.map(actions(glimpse), &action_usage/1)
    }
  end

  @doc "The actions of `glimpse` (`c:Glimpse.actions/0`), or none."
  @spec actions(module()) :: [Glimpse.action_spec()]
  def actions(glimpse) do
    Code.ensure_loaded(glimpse)
    if function_exported?(glimpse, :actions, 0), do: glimpse.actions(), else: []
  end

  defp action_usage({name, args, switches}) do
    Enum.join(
      ["glimpse act ID", name] ++
        Enum.map(args, fn {arg, _type} -> String.upcase(arg) end) ++
        Enum.map(switches, &"[#{switch_usage(&1)}]"),
      " "
    )
  end

  defp switch(key), do: "--" <> String.replace(Atom.to_string(key), "_", "-")

  defp switch_usage({key, type}) when type in [:boolean, :count], do: switch(key)
  defp switch_usage({key, _type}), do: "#{switch(key)} #{String.upcase(Atom.to_string(key))}"

  defp score(glimpse, query_words) do
    description_words = words(glimpse.description())

    query_words
    |> Enum.map(fn word ->
      cond do
        matches?(word, [glimpse.name()]) -> @name_score
        matches?(word, glimpse.tags()) -> @tag_score
        matches?(word, description_words) -> @description_score
        true -> 0
      end
    end)
    |> Enum.sum()
  end

  defp matches?(word, candidates),
    do: Enum.any?(candidates, &(&1 == word or &1 <> "s" == word or word <> "s" == &1))

  defp words(text) do
    text
    |> String.downcase()
    |> String.split(~r/[^a-z0-9]+/, trim: true)
    |> Enum.reject(&(String.length(&1) < 3 or &1 in @filler))
  end
end
