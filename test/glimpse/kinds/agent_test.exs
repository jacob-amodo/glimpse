defmodule Glimpse.Kinds.AgentTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Agent

  @moduletag :tmp_dir

  defp prompt(text),
    do: JSON.encode!(%{"type" => "user", "message" => %{"content" => text}}) <> "\n"

  defp session(dir, text) do
    path = Path.join(dir, "session.jsonl")
    File.write!(path, text)
    path
  end

  test "opens at the end, with what it needs to follow", %{tmp_dir: dir} do
    path = session(dir, prompt("hi"))

    assert {:ok, content} = Agent.validate(%{"path" => path, "lines" => 10})

    assert content == %{
             "utterances" => [%{"speaker" => "You", "text" => "hi"}],
             "lines" => 10,
             "size" => 20.0,
             "start" => "end",
             "echo_messages" => true,
             "path" => path,
             "offset" => byte_size(prompt("hi"))
           }
  end

  test "follow appends what the session wrote since", %{tmp_dir: dir} do
    path = session(dir, prompt("one"))
    {:ok, content} = Agent.validate(%{"path" => path})
    assert {:ok, ^content, []} = Agent.follow(content)

    File.write!(path, prompt("two"), [:append])
    assert {:ok, followed, [command]} = Agent.follow(content)

    assert command == %{
             "cmd" => "append",
             "utterances" => [%{"speaker" => "You", "text" => "two"}]
           }

    assert length(followed["utterances"]) == 2
    assert {:ok, ^followed, []} = Agent.follow(followed)
  end

  test "rejects other files and bad view parameters", %{tmp_dir: dir} do
    assert {:error, "agent: not a session" <> _} =
             Agent.validate(%{"path" => Path.join(dir, "a.txt")})

    assert {:error, "agent: no such file" <> _} =
             Agent.validate(%{"path" => Path.join(dir, "x.jsonl")})

    assert {:error, "agent: path must be absolute" <> _} = Agent.validate(%{"path" => "s.jsonl"})
    path = session(dir, "")
    assert {:error, "agent: lines" <> _} = Agent.validate(%{"path" => path, "lines" => 1})

    assert {:error, "agent: unknown parameters" <> _} =
             Agent.validate(%{"path" => path, "x" => 1})
  end

  test "actions are the transcript's" do
    content = %{
      "utterances" => [
        %{"speaker" => "You", "text" => "a"},
        %{"speaker" => "Bash", "text" => "mix test"}
      ]
    }

    assert {:ok, %{"item" => 1}, %{"utterance" => 2, "speaker" => "Bash"}} =
             Agent.act("find", %{"text" => "bash"}, content)

    assert {:error, "agent: utterance must be 1 to 2, got 3"} =
             Agent.act("goto", %{"utterance" => 3}, content)
  end

  test "meets the Glimpse contract" do
    assert Glimpse.Kinds.check(Agent) == :ok
  end
end
