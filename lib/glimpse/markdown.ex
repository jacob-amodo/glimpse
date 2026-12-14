defmodule Glimpse.Markdown do
  @moduledoc """
  Markdown to styled runs, for views that draw text line by line.

  A run is `%{"text" => ..., "style" => style, "url" => ...}`; `"style"` is
  `"bold"`, `"code"` or `"link"` (with `"url"`), and absent for plain text.
  The runs' texts joined give the plain text. Blocks (paragraphs, headings,
  list items, table rows, code lines) are separated by `"\\n"`.

  Kept: links (`[text](url)`, `<url>`, bare `http(s)` URLs, images as links),
  bold and headings (bold), inline code and fenced code (code; at most
  #{8} lines a block), list items (`• ` or their number), table rows (cells
  joined by ` · `). Dropped: italic and strike-through markers, quote marks,
  rules, table separator rows and blank lines. Whitespace inside a block is
  put on one line.
  """

  @type run :: %{required(String.t()) => String.t()}

  @max_code_lines 8

  @inline ~r/
    `([^`\n]+)`
    | !\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)
    | \[([^\]]+)\]\(([^)\s]+)(?:\s+"[^"]*")?\)
    | <(https?:\/\/[^>\s]+)>
    | \*\*(.+?)\*\*
    | (?<![\w])__(.+?)__(?![\w])
    | ~~(.+?)~~
    | (?<![\w*])\*(?![\s*])(.+?)(?<![\s*])\*(?![\w*])
    | (?<![\w])_(?![\s_])(.+?)(?<![\s_])_(?![\w])
    | (https?:\/\/[^\s<>()\[\]]*[^\s<>()\[\].,;:!?'"])
  /xu

  @doc """
  The runs of `markdown`. Options: `:base`, a folder that relative link
  targets are expanded against (without it they are left as written).

      iex> Glimpse.Markdown.runs("See **[docs](https://x.org)** and `mix`")
      [%{"text" => "See "}, %{"text" => "docs", "style" => "link", "url" => "https://x.org"},
       %{"text" => " and "}, %{"text" => "mix", "style" => "code"}]
  """
  @spec runs(String.t(), keyword()) :: [run()]
  def runs(markdown, opts \\ []) when is_binary(markdown) do
    markdown
    |> String.split(~r/\r?\n/)
    |> blocks()
    |> Enum.map(&block_runs(&1, opts[:base]))
    |> Enum.reject(&(&1 == []))
    |> Enum.intersperse([%{"text" => "\n"}])
    |> List.flatten()
    |> merge()
  end

  @doc "The plain text of `runs`."
  @spec text([run()]) :: String.t()
  def text(runs), do: Enum.map_join(runs, & &1["text"])

  @doc "`runs` cut to `max` characters of text, ending with ` …` if cut."
  @spec truncate([run()], pos_integer()) :: [run()]
  def truncate(runs, max) do
    if String.length(text(runs)) <= max, do: runs, else: cut(runs, max, [])
  end

  defp cut([run | rest], left, acc) do
    length = String.length(run["text"])

    if length < left,
      do: cut(rest, left - length, [run | acc]),
      else:
        Enum.reverse([
          %{"text" => " …"},
          %{run | "text" => String.slice(run["text"], 0, left)} | acc
        ])
  end

  # Blocks: {:para, text}, {:quote, text}, {:heading, text}, {:item, prefix, text},
  # {:row, [cell]}, {:code, [line]}.
  defp blocks(lines), do: blocks(lines, nil, [])

  defp blocks([], open, acc), do: Enum.reverse(close(open, acc))

  defp blocks([line | rest], {:code, code}, acc) do
    if fence?(line),
      do: blocks(rest, nil, [{:code, Enum.reverse(code)} | acc]),
      else: blocks(rest, {:code, [line | code]}, acc)
  end

  defp blocks([line | rest], open, acc) do
    trimmed = String.trim(line)

    cond do
      fence?(line) ->
        blocks(rest, {:code, []}, close(open, acc))

      trimmed == "" ->
        blocks(rest, nil, close(open, acc))

      rule?(trimmed) ->
        blocks(rest, nil, close(open, acc))

      heading = heading(trimmed) ->
        blocks(rest, nil, [{:heading, heading} | close(open, acc)])

      item = item(trimmed) ->
        blocks(rest, item, close(open, acc))

      table_row?(trimmed) ->
        blocks(rest, nil, row(trimmed) ++ close(open, acc))

      quote_start?(trimmed, open) ->
        blocks(rest, {:quote, unquote_line(trimmed)}, close(open, acc))

      true ->
        blocks(rest, continue(open, unquote_line(trimmed)), close_unless_open(open, acc))
    end
  end

  defp close(nil, acc), do: acc
  defp close(block, acc), do: [block | acc]

  # A paragraph or list item goes on with the next line; anything else is closed.
  defp close_unless_open({:para, _}, acc), do: acc
  defp close_unless_open({:item, _, _}, acc), do: acc
  defp close_unless_open({:quote, _}, acc), do: acc
  defp close_unless_open(open, acc), do: close(open, acc)

  defp continue({:para, text}, line), do: {:para, text <> " " <> line}
  defp continue({:item, prefix, text}, line), do: {:item, prefix, text <> " " <> line}
  defp continue({:quote, text}, line), do: {:quote, text <> " " <> line}
  defp continue(_other, line), do: {:para, line}

  defp fence?(line), do: line =~ ~r/^\s*(```|~~~)/
  defp rule?(line), do: line =~ ~r/^([-*_])(\s*\1){2,}$/

  defp heading(line) do
    case Regex.run(~r/^\#{1,6}\s+(.*?)\s*#*$/, line) do
      [_all, text] -> text
      nil -> nil
    end
  end

  defp item(line) do
    case Regex.run(~r/^(?:([-*+])|(\d+)[.)])\s+(.*)$/, line) do
      [_all, _bullet, "", text] -> {:item, "• ", text}
      [_all, "", number, text] -> {:item, number <> ". ", text}
      nil -> nil
    end
  end

  defp table_row?(line), do: String.starts_with?(line, "|") and String.ends_with?(line, "|")

  defp row(line) do
    cells = line |> String.slice(1..-2//1) |> String.split("|") |> Enum.map(&String.trim/1)
    if Enum.all?(cells, &(&1 =~ ~r/^:?-*:?$/)), do: [], else: [{:row, cells}]
  end

  # A quote starts a block of its own, unless it goes on from a quote line.
  defp quote_start?(_line, {:quote, _text}), do: false
  defp quote_start?(line, _open), do: String.starts_with?(line, ">")

  defp unquote_line(line), do: String.replace(line, ~r/^(>\s?)+/, "")

  defp block_runs({kind, text}, base) when kind in [:para, :quote],
    do: text |> inline(base) |> tidy()

  defp block_runs({:heading, text}, base),
    do: text |> inline(base) |> tidy() |> Enum.map(&embolden/1)

  defp block_runs({:item, prefix, text}, base),
    do: [%{"text" => prefix} | tidy(inline(text, base))]

  defp block_runs({:row, cells}, base) do
    cells
    |> Enum.map(&(&1 |> inline(base) |> tidy()))
    |> Enum.reject(&(&1 == []))
    |> Enum.intersperse([%{"text" => " · "}])
    |> List.flatten()
  end

  defp block_runs({:code, lines}, _base) do
    lines = lines |> Enum.reject(&(String.trim(&1) == ""))
    shown = Enum.take(lines, @max_code_lines)
    shown = if length(lines) > @max_code_lines, do: shown ++ ["…"], else: shown

    shown
    |> Enum.map(&[%{"text" => String.trim_trailing(&1), "style" => "code"}])
    |> Enum.intersperse([%{"text" => "\n"}])
    |> List.flatten()
  end

  defp embolden(%{"style" => _} = run), do: run
  defp embolden(run), do: Map.put(run, "style", "bold")

  # Inline markup to runs.
  defp inline(text, base) do
    {runs, last} =
      @inline
      |> Regex.scan(text, return: :index)
      |> Enum.reduce({[], 0}, fn [{start, length} | groups], {runs, from} ->
        plain = %{"text" => binary_part(text, from, start - from)}
        {[markup(text, groups, base), plain | runs], start + length}
      end)

    Enum.reverse([%{"text" => binary_part(text, last, byte_size(text) - last)} | runs])
    |> List.flatten()
  end

  # The first group that matched says which markup it is.
  defp markup(text, groups, base) do
    part = fn n ->
      case Enum.at(groups, n, {-1, 0}) do
        {start, length} when start >= 0 -> binary_part(text, start, length)
        _unmatched -> nil
      end
    end

    first = Enum.find(0..11, &part.(&1))
    markup(first, part.(first), part, base)
  end

  defp markup(0, code, _part, _base), do: %{"text" => code, "style" => "code"}
  defp markup(1, alt, part, base), do: link(nonempty(alt, "image"), part.(2), base)
  defp markup(3, text, part, base), do: link(strip_marks(text), part.(4), base)

  defp markup(group, bold, _part, base) when group in [6, 7],
    do: bold |> inline(base) |> Enum.map(&embolden/1)

  defp markup(group, plain, _part, base) when group in [8, 9, 10], do: inline(plain, base)
  defp markup(_autolink_or_url, url, _part, base), do: link(url, url, base)

  defp nonempty(text, default), do: if(String.trim(text) == "", do: default, else: text)
  defp strip_marks(text), do: String.replace(text, ~r/\*\*|__|`|~~/, "")

  defp link(text, target, base) do
    case resolve(target, base) do
      nil -> %{"text" => text}
      url -> %{"text" => text, "style" => "link", "url" => url}
    end
  end

  # URLs as written; absolute paths as they are; relative paths against base.
  defp resolve("#" <> _anchor, _base), do: nil

  defp resolve(target, base) do
    cond do
      target =~ ~r/^[a-z][a-z0-9+.-]*:/i -> target
      String.starts_with?(target, "/") -> URI.decode(target)
      is_binary(base) -> target |> URI.decode() |> Path.expand(base)
      true -> target
    end
  end

  # Whitespace on one line, none at the ends; empty plain runs dropped.
  defp tidy(runs) do
    runs
    |> Enum.map(&Map.update!(&1, "text", fn text -> String.replace(text, ~r/\s+/u, " ") end))
    |> trim_ends()
    |> Enum.reject(&(&1["text"] == ""))
  end

  defp trim_ends([]), do: []

  defp trim_ends(runs) do
    [first | rest] = runs
    runs = [Map.update!(first, "text", &String.trim_leading/1) | rest]
    {init, [last]} = Enum.split(runs, -1)
    init ++ [Map.update!(last, "text", &String.trim_trailing/1)]
  end

  # Neighbouring runs of the same style (and link) become one.
  defp merge(runs) do
    runs
    |> Enum.reject(&(&1["text"] == ""))
    |> Enum.reduce([], fn
      run, [prev | acc] = all ->
        if Map.delete(run, "text") == Map.delete(prev, "text"),
          do: [%{prev | "text" => prev["text"] <> run["text"]} | acc],
          else: [run | all]

      run, [] ->
        [run]
    end)
    |> Enum.reverse()
  end
end
