defmodule Glimpse.Transcript do
  @moduledoc """
  Turns transcript text into utterances: one per non-blank line, in order.

  Accepted on each line, and removed from the text:

    * a leading timestamp: `[00:01:02]`, `(1:02)` or `00:01:02`, alone or
      followed by `-`;
    * a leading dash, as Notion puts before some lines (`-Thanks.`), or a
      Markdown bullet (`- `, `* `);
    * a speaker label, `Name: text`, where the name is one to three words,
      each starting with a capital letter or a digit (`Jacob:`,
      `Speaker 2:`), at most 32 characters.

  Lines that are only a timestamp or a label are dropped.
  """

  @type utterance :: %{required(String.t()) => String.t() | nil}

  @timestamp ~r/\A(?:\[\d{1,2}(?::\d{2}){1,2}\]|\(\d{1,2}(?::\d{2}){1,2}\)|\d{1,2}(?::\d{2}){1,2})\s*(?:[-–—]\s*)?/u
  @dash ~r/\A(?:[-–—*]\s*)/u
  @speaker ~r/\A((?:[\p{Lu}\d][\p{L}\d.'’-]*)(?: [\p{Lu}\d][\p{L}\d.'’-]*){0,2}):\s+(.*)\z/u

  @doc """
  Utterances in `text`, each `%{"speaker" => name | nil, "text" => text}`.

      iex> Glimpse.Transcript.parse("[00:01] Ana: Hello\\n\\n-Thanks.")
      [%{"speaker" => "Ana", "text" => "Hello"}, %{"speaker" => nil, "text" => "Thanks."}]
  """
  @spec parse(String.t()) :: [utterance()]
  def parse(text) do
    text
    |> String.split(~r/\R/u)
    |> Enum.map(&utterance/1)
    |> Enum.reject(&(&1["text"] == ""))
  end

  defp utterance(line) do
    line =
      line
      |> String.trim()
      |> String.replace(@timestamp, "")
      |> String.replace(@dash, "")

    case Regex.run(@speaker, line) do
      [_all, speaker, text] when byte_size(speaker) <= 32 ->
        %{"speaker" => speaker, "text" => String.trim(text)}

      _no_speaker ->
        %{"speaker" => nil, "text" => line}
    end
  end
end
