defmodule Glimpse.TextNav do
  @moduledoc """
  The navigation actions shared by text glimpses (transcript, email): jump to
  an item (an utterance, a paragraph) or a fraction of the way through,
  find text, and clear the marks. Items are numbered from 1 for Claude.

    * `goto --<unit> N` or `goto --fraction F` (0 start, 0.5 halfway, 1 end):
      jumps to the item and marks it.
    * `find TEXT [--match K]`: items containing TEXT, any case; marks them
      all and jumps to the K-th (default 1).
    * `unmark`: removes the marks.

  Helper commands, indexes from 0: `{"cmd": "goto", "item": i, "marks":
  [i, ...]}` and `{"cmd": "mark", "items": []}`. `GlimpseStepTextView`
  handles them.
  """

  @doc "The action specs for a glimpse whose items are called `unit` (e.g. `\"paragraph\"`)."
  @spec actions(String.t()) :: [Glimpse.action_spec()]
  def actions(unit),
    do: [
      {"goto", [], [{String.to_atom(unit), :integer}, {:fraction, :float}]},
      {"find", [{"text", :string}], [match: :integer]},
      {"unmark", [], []}
    ]

  @doc """
  Runs `action` over `texts`, the searchable text of each item. `unit` names
  the items in parameters and results, `name` the glimpse in errors. The
  result has the item's number (under `unit`), `"of"` (the count) and
  `"text"`; `find` adds `"matches"` and `"match"`.
  """
  @spec act(String.t(), map(), [String.t()], String.t(), String.t()) ::
          {:ok, map(), map()} | {:error, String.t()}
  def act("goto", params, texts, unit, name) do
    with {:ok, index} <- goto_index(params, length(texts), unit, name) do
      jump(texts, index, [index], unit, %{})
    end
  end

  def act("find", %{"text" => text} = params, texts, unit, name)
      when is_binary(text) and text != "" do
    match = Map.get(params, "match", 1)

    with :ok <- only_keys(params, ~w(text match), name),
         [_ | _] = matches <- matches(texts, text),
         {:ok, index} <- nth_match(matches, match, name) do
      jump(texts, index, matches, unit, %{
        "matches" => Enum.map(matches, &(&1 + 1)),
        "match" => match
      })
    else
      [] -> {:error, "#{name}: no #{unit} contains #{inspect(text)}"}
      {:error, message} -> {:error, message}
    end
  end

  def act("find", _params, _texts, _unit, name), do: {:error, "#{name}: find needs some text"}

  def act("unmark", params, _texts, _unit, name) do
    with :ok <- only_keys(params, [], name),
         do: {:ok, %{"cmd" => "mark", "items" => []}, %{"marks" => 0}}
  end

  def act(action, _params, _texts, _unit, name),
    do: {:error, "#{name}: unknown action #{inspect(action)}"}

  defp goto_index(params, count, unit, name) do
    case {Map.to_list(params), unit} do
      {[{unit, n}], unit} -> item_index(n, count, unit, name)
      {[{"fraction", f}], _unit} -> fraction_index(f, count, name)
      _other -> {:error, "#{name}: goto takes one of --#{unit} N or --fraction F"}
    end
  end

  defp item_index(n, count, _unit, _name) when is_integer(n) and n >= 1 and n <= count,
    do: {:ok, n - 1}

  defp item_index(n, count, unit, name),
    do: {:error, "#{name}: #{unit} must be 1 to #{count}, got #{inspect(n)}"}

  defp fraction_index(f, count, _name) when is_number(f) and f >= 0 and f <= 1,
    do: {:ok, round(f * (count - 1))}

  defp fraction_index(f, _count, name),
    do: {:error, "#{name}: fraction must be 0 to 1, got #{inspect(f)}"}

  defp matches(texts, text) do
    needle = String.downcase(text)

    for {item, index} <- Enum.with_index(texts),
        String.contains?(String.downcase(item), needle),
        do: index
  end

  defp nth_match(matches, k, _name) when is_integer(k) and k >= 1 and k <= length(matches),
    do: {:ok, Enum.at(matches, k - 1)}

  defp nth_match(matches, k, name),
    do: {:error, "#{name}: match must be 1 to #{length(matches)}, got #{inspect(k)}"}

  defp jump(texts, index, marks, unit, extra) do
    result =
      Map.merge(extra, %{
        unit => index + 1,
        "of" => length(texts),
        "text" => Enum.at(texts, index)
      })

    {:ok, %{"cmd" => "goto", "item" => index, "marks" => marks}, result}
  end

  defp only_keys(params, keys, name) do
    case Map.keys(params) -- keys do
      [] -> :ok
      extra -> {:error, "#{name}: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end
end
