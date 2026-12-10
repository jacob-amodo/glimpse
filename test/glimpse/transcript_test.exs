defmodule Glimpse.TranscriptTest do
  use ExUnit.Case, async: true

  alias Glimpse.Transcript

  doctest Transcript

  defp texts(text), do: Enum.map(Transcript.parse(text), &{&1["speaker"], &1["text"]})

  test "one utterance per non-blank line, in order" do
    assert texts("First.\n\n  Second.  \r\nThird.\n") ==
             [{nil, "First."}, {nil, "Second."}, {nil, "Third."}]
  end

  test "drops timestamps, Notion dashes and bullets" do
    assert texts("[00:01:02] One\n(1:02) Two\n00:03 - Three\n-Four\n- Five\n* Six\n— Seven") ==
             Enum.map(~w(One Two Three Four Five Six Seven), &{nil, &1})
  end

  test "keeps speaker labels of one to three capitalised words" do
    assert texts("Ana: Hi\nSpeaker 2: Yes\nJean-Luc O'Neil: Sure\n[00:10] Bo: Ok") ==
             [{"Ana", "Hi"}, {"Speaker 2", "Yes"}, {"Jean-Luc O'Neil", "Sure"}, {"Bo", "Ok"}]
  end

  test "a colon inside a sentence is not a speaker" do
    for line <- [
          "So the idea here is: we tag them",
          "note: lower case",
          "Ratio 3:1 is fine",
          "One Two Three Four: too many words"
        ] do
      assert texts(line) == [{nil, line}], line
    end
  end

  test "drops lines that are only a timestamp or a dash" do
    assert texts("[00:01]\n-\nText") == [{nil, "Text"}]
  end
end
