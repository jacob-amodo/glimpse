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

  `Glimpse.TextNav`'s, over utterances (numbered from 1, in file order):
  `goto --utterance N | --fraction F`, `find TEXT [--match K]`, `unmark`.
  A jump puts the utterance's first line at the bottom, as the current
  line, and marks it with a dot. Results add the utterance's `"speaker"`.
  """

  @behaviour Glimpse

  alias Glimpse.{TextNav, Transcript}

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
  def actions, do: TextNav.actions("utterance")

  @impl true
  def act(action, params, %{"utterances" => utterances}) do
    texts = Enum.map(utterances, &searchable/1)

    with {:ok, command, %{"utterance" => n} = result} <-
           TextNav.act(action, params, texts, "utterance", "transcript") do
      utterance = Enum.at(utterances, n - 1)

      {:ok, command,
       %{result | "text" => utterance["text"]} |> Map.put("speaker", utterance["speaker"])}
    end
  end

  defp searchable(%{"speaker" => nil, "text" => text}), do: text
  defp searchable(%{"speaker" => speaker, "text" => text}), do: "#{speaker}: #{text}"

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- no_extra_keys(params),
         :ok <- absolute(path),
         {:ok, text} <- read(path),
         {:ok, utterances} <- utterances(text, path),
         {:ok, view} <- check_view(params, "transcript") do
      {:ok, Map.put(view, "utterances", utterances)}
    end
  end

  def validate(_params), do: {:error, "transcript: path is required (a text file)"}

  @doc """
  Checks `"lines"` and `"size"` in `params`, with their defaults, for any
  glimpse that uses the transcript helper. `name` starts error messages.
  """
  @spec check_view(map(), String.t()) :: {:ok, %{String.t() => number()}} | {:error, String.t()}
  def check_view(params, name) do
    with {:ok, lines} <- lines(Map.get(params, "lines", @default_lines)),
         {:ok, size} <- size(Map.get(params, "size", @default_size)) do
      {:ok, %{"lines" => lines, "size" => size}}
    else
      {:error, "transcript: " <> message} -> {:error, "#{name}: #{message}"}
    end
  end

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
