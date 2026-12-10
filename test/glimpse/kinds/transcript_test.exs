defmodule Glimpse.Kinds.TranscriptTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Transcript

  @moduletag :tmp_dir

  defp file(dir, text) do
    path = Path.join(dir, "t.txt")
    File.write!(path, text)
    path
  end

  test "sends the utterances with default lines and size", %{tmp_dir: dir} do
    path = file(dir, "Ana: Hello\nBye\n")

    assert Transcript.validate(%{"path" => path}) ==
             {:ok,
              %{
                "utterances" => [
                  %{"speaker" => "Ana", "text" => "Hello"},
                  %{"speaker" => nil, "text" => "Bye"}
                ],
                "lines" => 15,
                "size" => 20.0
              }}
  end

  test "takes lines and size", %{tmp_dir: dir} do
    assert {:ok, %{"lines" => 10, "size" => 30.0}} =
             Transcript.validate(%{"path" => file(dir, "x"), "lines" => 10, "size" => 30})
  end

  test "rejects bad lines and size", %{tmp_dir: dir} do
    path = file(dir, "x")

    for {key, value} <- [
          {"lines", 2},
          {"lines", 61},
          {"lines", 5.5},
          {"size", 9},
          {"size", "big"}
        ] do
      assert {:error, message} = Transcript.validate(%{"path" => path, key => value})
      assert message =~ key
    end
  end

  test "rejects relative, missing, empty, binary and unknown input", %{tmp_dir: dir} do
    assert {:error, "transcript: path is required" <> _} = Transcript.validate(%{})
    assert {:error, msg} = Transcript.validate(%{"path" => "t.txt"})
    assert msg =~ "absolute"
    assert {:error, msg} = Transcript.validate(%{"path" => Path.join(dir, "nope.txt")})
    assert msg =~ "nope.txt"
    assert {:error, msg} = Transcript.validate(%{"path" => dir})
    assert msg =~ "regular file"
    assert {:error, msg} = Transcript.validate(%{"path" => file(dir, "\n  \n")})
    assert msg =~ "no text"
    assert {:error, msg} = Transcript.validate(%{"path" => file(dir, <<0xFF, 0xFE>>)})
    assert msg =~ "UTF-8"
    assert {:error, msg} = Transcript.validate(%{"path" => file(dir, "x"), "speed" => 2})
    assert msg =~ "speed"
  end

  test "meets the Glimpse contract" do
    assert Glimpse.Kinds.check(Transcript) == :ok
  end
end

defmodule Glimpse.Kinds.TranscriptActionsTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Transcript

  @content %{
    "utterances" => [
      %{"speaker" => nil, "text" => "Kipster flock on Monday"},
      %{"speaker" => "Ana", "text" => "Tripod for a day"},
      %{"speaker" => nil, "text" => "Another kipster flock later"},
      %{"speaker" => nil, "text" => "Batteries"},
      %{"speaker" => nil, "text" => "The end"}
    ],
    "lines" => 15,
    "size" => 20.0
  }

  defp act(action, params), do: Transcript.act(action, params, @content)

  test "goto an utterance, numbered from 1" do
    assert act("goto", %{"utterance" => 2}) ==
             {:ok, %{"cmd" => "goto", "utterance" => 1, "marks" => [1]},
              %{"utterance" => 2, "of" => 5, "speaker" => "Ana", "text" => "Tripod for a day"}}
  end

  test "goto a fraction of the way through" do
    assert {:ok, %{"utterance" => 0}, %{"utterance" => 1}} = act("goto", %{"fraction" => 0})
    assert {:ok, %{"utterance" => 2}, %{"utterance" => 3}} = act("goto", %{"fraction" => 0.5})
    assert {:ok, %{"utterance" => 4}, %{"utterance" => 5}} = act("goto", %{"fraction" => 1})
  end

  test "goto rejects out-of-range, missing or both positions" do
    for params <- [
          %{"utterance" => 0},
          %{"utterance" => 6},
          %{"fraction" => 1.5},
          %{},
          %{"utterance" => 1, "fraction" => 0.5}
        ] do
      assert {:error, "transcript: " <> _} = act("goto", params), inspect(params)
    end
  end

  test "find marks every match and jumps to the first, or the one asked for" do
    assert {:ok, %{"cmd" => "goto", "utterance" => 0, "marks" => [0, 2]},
            %{"matches" => [1, 3], "match" => 1, "utterance" => 1}} =
             act("find", %{"text" => "KIPSTER"})

    assert {:ok, %{"utterance" => 2}, %{"match" => 2, "utterance" => 3}} =
             act("find", %{"text" => "kipster", "match" => 2})
  end

  test "find searches speakers too" do
    assert {:ok, _command, %{"matches" => [2]}} = act("find", %{"text" => "ana"})
  end

  test "find reports no match and a bad match number" do
    assert {:error, message} = act("find", %{"text" => "zebra"})
    assert message =~ "zebra"
    assert {:error, message} = act("find", %{"text" => "kipster", "match" => 3})
    assert message =~ "1 to 2"
    assert {:error, _message} = act("find", %{"text" => ""})
  end

  test "unmark clears the dots without moving" do
    assert act("unmark", %{}) == {:ok, %{"cmd" => "mark", "utterances" => []}, %{"marks" => 0}}
  end

  test "unknown actions are errors" do
    assert {:error, message} = act("play", %{})
    assert message =~ "play"
  end

  test "every action is listed" do
    assert Enum.map(Transcript.actions(), &elem(&1, 0)) == ~w(goto find unmark)
  end
end
