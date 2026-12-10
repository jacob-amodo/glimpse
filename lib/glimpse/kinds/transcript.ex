defmodule Glimpse.Kinds.Transcript do
  @moduledoc """
  Transcript glimpse: a past transcript in a slightly translucent window,
  about ten words wide, read like a teleprompter. The bottom line is the
  current one, white and larger; earlier lines sit above it, grey and
  smaller, darker the older they are. Scrolling moves the text one line at a
  time (wheel, trackpad, arrow keys, space), never by part of a line.

  Parameters:

    * `"path"` (required): absolute path to a UTF-8 text file, one utterance
      per line, parsed by `Glimpse.Transcript` (timestamps and dashes
      dropped, `Name:` labels kept as speakers).
    * `"lines"`: lines visible, 3 to 60, default 15.
    * `"size"`: font size of the current line in points, 10 to 72,
      default 20; earlier lines are 80 % of it.

  Content sent to the helper: `"utterances"` (a list of
  `%{"speaker" => name | nil, "text" => text}`), `"lines"` and `"size"`.

  ## Actions

  Utterances are numbered from 1, in file order. A jump puts the utterance's
  first line at the bottom, as the current line, and marks it with a dot.

    * `goto --utterance N` or `goto --fraction F` (0 = start, 0.5 = halfway,
      1 = end).
    * `find TEXT [--match K]`: utterances containing TEXT (any case, speaker
      included); jumps to the K-th (default 1) and marks them all.
    * `unmark`: removes the dots.

  Helper commands: `{"cmd": "goto", "utterance": i, "marks": [i, ...]}` and
  `{"cmd": "mark", "utterances": []}`, with indexes from 0.
  """

  @behaviour Glimpse

  alias Glimpse.Transcript

  @keys ~w(path lines size)
  @max_bytes 5_000_000
  @default_lines 15
  @default_size 20.0

  @impl true
  def name, do: "transcript"

  @impl true
  def description,
    do:
      "Shows a past transcript (a text file, one utterance per line, e.g. a Notion " <>
        "meeting transcript) in a translucent window, scrolled line by line: the " <>
        "latest line white and large, earlier lines fading to grey."

  @impl true
  def tags,
    do:
      ~w(transcript meeting notes captions subtitles speech conversation call notion teleprompter)

  @impl true
  def helper, do: "transcript-glimpse"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: [lines: :integer, size: :float]

  @impl true
  def actions,
    do: [
      {"goto", [], [utterance: :integer, fraction: :float]},
      {"find", [{"text", :string}], [match: :integer]},
      {"unmark", [], []}
    ]

  @impl true
  def act("goto", params, %{"utterances" => utterances}) do
    count = length(utterances)

    with {:ok, index} <- goto_index(params, count) do
      jump(utterances, index, [index], %{})
    end
  end

  def act("find", %{"text" => text} = params, %{"utterances" => utterances})
      when is_binary(text) and text != "" do
    with :ok <- only_keys(params, ~w(text match)),
         [_ | _] = matches <- matches(utterances, text),
         {:ok, index} <- nth_match(matches, Map.get(params, "match", 1)) do
      numbers = Enum.map(matches, &(&1 + 1))

      jump(utterances, index, matches, %{
        "matches" => numbers,
        "match" => Map.get(params, "match", 1)
      })
    else
      [] -> {:error, "transcript: no utterance contains #{inspect(text)}"}
      {:error, message} -> {:error, message}
    end
  end

  def act("find", _params, _content), do: {:error, "transcript: find needs some text"}

  def act("unmark", params, _content) do
    with :ok <- only_keys(params, []),
         do: {:ok, %{"cmd" => "mark", "utterances" => []}, %{"marks" => 0}}
  end

  def act(action, _params, _content),
    do: {:error, "transcript: unknown action #{inspect(action)}"}

  defp goto_index(%{"utterance" => n} = params, count) when map_size(params) == 1 do
    if is_integer(n) and n in 1..count//1,
      do: {:ok, n - 1},
      else: {:error, "transcript: utterance must be 1 to #{count}, got #{inspect(n)}"}
  end

  defp goto_index(%{"fraction" => f} = params, count) when map_size(params) == 1 do
    if is_number(f) and f >= 0 and f <= 1,
      do: {:ok, round(f * (count - 1))},
      else: {:error, "transcript: fraction must be 0 to 1, got #{inspect(f)}"}
  end

  defp goto_index(_params, _count),
    do: {:error, "transcript: goto takes one of --utterance N or --fraction F"}

  defp matches(utterances, text) do
    needle = String.downcase(text)

    for {utterance, index} <- Enum.with_index(utterances),
        String.contains?(String.downcase("#{utterance["speaker"]} #{utterance["text"]}"), needle),
        do: index
  end

  defp nth_match(matches, k) when is_integer(k) and k >= 1 and k <= length(matches),
    do: {:ok, Enum.at(matches, k - 1)}

  defp nth_match(matches, k),
    do: {:error, "transcript: match must be 1 to #{length(matches)}, got #{inspect(k)}"}

  defp jump(utterances, index, marks, extra) do
    utterance = Enum.at(utterances, index)

    result =
      Map.merge(extra, %{
        "utterance" => index + 1,
        "of" => length(utterances),
        "speaker" => utterance["speaker"],
        "text" => utterance["text"]
      })

    {:ok, %{"cmd" => "goto", "utterance" => index, "marks" => marks}, result}
  end

  defp only_keys(params, keys) do
    case Map.keys(params) -- keys do
      [] ->
        :ok

      extra ->
        {:error, "transcript: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- no_extra_keys(params),
         :ok <- absolute(path),
         {:ok, text} <- read(path),
         {:ok, utterances} <- utterances(text, path),
         {:ok, lines} <- lines(Map.get(params, "lines", @default_lines)),
         {:ok, size} <- size(Map.get(params, "size", @default_size)) do
      {:ok, %{"utterances" => utterances, "lines" => lines, "size" => size}}
    end
  end

  def validate(_params), do: {:error, "transcript: path is required (a text file)"}

  defp no_extra_keys(params) do
    case Map.keys(params) -- @keys do
      [] ->
        :ok

      extra ->
        {:error, "transcript: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp absolute(path) do
    if Path.type(path) == :absolute,
      do: :ok,
      else: {:error, "transcript: path must be absolute, got #{path}"}
  end

  defp read(path) do
    with {:ok, %File.Stat{type: :regular, size: size}} <- File.stat(path),
         true <- size <= @max_bytes,
         {:ok, text} <- File.read(path),
         true <- String.valid?(text) do
      {:ok, text}
    else
      {:ok, %File.Stat{}} ->
        {:error, "transcript: not a regular file: #{path}"}

      false ->
        {:error, "transcript: #{path} is not UTF-8 text under 5 MB"}

      {:error, reason} ->
        {:error, "transcript: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp utterances(text, path) do
    case Transcript.parse(text) do
      [] -> {:error, "transcript: no text in #{path}"}
      utterances -> {:ok, utterances}
    end
  end

  defp lines(value) when is_integer(value) and value in 3..60, do: {:ok, value}

  defp lines(value),
    do: {:error, "transcript: lines must be a whole number from 3 to 60, got #{inspect(value)}"}

  defp size(value) when is_number(value) and value >= 10 and value <= 72, do: {:ok, value / 1}

  defp size(value),
    do: {:error, "transcript: size must be 10 to 72 points, got #{inspect(value)}"}
end
