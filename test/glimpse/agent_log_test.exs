defmodule Glimpse.AgentLogTest do
  use ExUnit.Case, async: true

  alias Glimpse.AgentLog

  @moduletag :tmp_dir

  defp line(entry), do: JSON.encode!(entry) <> "\n"

  defp user(content, extra \\ %{}),
    do:
      Map.merge(
        %{"type" => "user", "message" => %{"role" => "user", "content" => content}},
        extra
      )

  defp assistant(blocks, extra \\ %{}),
    do:
      Map.merge(
        %{"type" => "assistant", "message" => %{"role" => "assistant", "content" => blocks}},
        extra
      )

  test "prompts, replies and tool calls" do
    data =
      line(user("Run the **tests**\nplease")) <>
        line(%{"type" => "queue-operation", "operation" => "enqueue"}) <>
        line(
          assistant([
            %{"type" => "thinking", "thinking" => "hmm"},
            %{"type" => "text", "text" => "Running `mix test`."}
          ])
        ) <>
        line(
          assistant([
            %{
              "type" => "tool_use",
              "name" => "Bash",
              "input" => %{"command" => "mix test\nmore", "description" => "Run tests"}
            }
          ])
        ) <>
        line(user([%{"type" => "tool_result", "content" => "ok"}])) <>
        line(
          assistant([
            %{
              "type" => "tool_use",
              "name" => "Edit",
              "input" => %{"file_path" => "/a/b/lib/x.ex"}
            }
          ])
        ) <>
        line(
          assistant([
            %{
              "type" => "tool_use",
              "name" => "mcp__f6__get_message",
              "input" => %{"messageId" => "1"}
            }
          ])
        ) <>
        line(
          assistant([
            %{"type" => "tool_use", "name" => "mcp__ccd_turn__update_plan", "input" => %{}}
          ])
        )

    assert AgentLog.parse(data) == [
             %{
               "speaker" => "You",
               "text" => "Run the tests please",
               "runs" => [
                 %{"text" => "Run the "},
                 %{"text" => "tests", "style" => "bold"},
                 %{"text" => " please"}
               ]
             },
             %{
               "speaker" => "Claude",
               "text" => "Running mix test.",
               "runs" => [
                 %{"text" => "Running "},
                 %{"text" => "mix test", "style" => "code"},
                 %{"text" => "."}
               ]
             },
             %{"speaker" => "Bash", "text" => "Run tests", "tool" => true},
             %{"speaker" => "Edit", "text" => "x.ex", "tool" => true},
             %{"speaker" => nil, "text" => "get_message", "tool" => true}
           ]
  end

  test "drops tagged blocks, meta, sidechain and summary lines, and bad JSON" do
    data =
      line(user("<system-reminder>\nnoise\n</system-reminder>")) <>
        line(user("Hello <system-reminder>x</system-reminder> there")) <>
        line(user("hidden", %{"isMeta" => true})) <>
        line(user("summary", %{"isCompactSummary" => true})) <>
        ~s({"type":"user", broken\n)

    assert AgentLog.parse(data) == [%{"speaker" => "You", "text" => "Hello there"}]
  end

  test "relative links are expanded against the session's folder" do
    entry = %{"cwd" => "/repo"}

    data =
      line(
        assistant([%{"type" => "text", "text" => "See [x.ex](lib/x.ex:4) and plain text"}], entry)
      )

    assert [%{"text" => "See x.ex and plain text", "runs" => [_, link, _]}] = AgentLog.parse(data)
    assert link == %{"text" => "x.ex", "style" => "link", "url" => "/repo/lib/x.ex:4"}
  end

  test "long text is cut" do
    [%{"text" => text}] =
      AgentLog.parse(
        line(assistant([%{"type" => "text", "text" => String.duplicate("a ", 3000)}]))
      )

    assert String.length(text) == 2002
    assert String.ends_with?(text, " …")
  end

  test "read continues from an offset and leaves a partial line", %{tmp_dir: dir} do
    path = Path.join(dir, "s.jsonl")
    first = line(user("one"))
    File.write!(path, first <> ~s({"type":"user","message":{"content":"tw))

    assert {:ok, [%{"text" => "one"}], offset} = AgentLog.read(path, 0)
    assert offset == byte_size(first)
    assert {:ok, [], ^offset} = AgentLog.read(path, offset)

    File.write!(path, first <> line(user("two")))
    assert {:ok, [%{"text" => "two"}], _end} = AgentLog.read(path, offset)
    assert {:error, _message} = AgentLog.read(Path.join(dir, "none.jsonl"), 0)
  end

  test "a subagent's file: the main agent's task, then the subagent" do
    side = %{"isSidechain" => true}

    data =
      line(user("Find the config", side)) <>
        line(assistant([%{"type" => "text", "text" => "Found it."}], side)) <>
        line(
          assistant(
            [%{"type" => "tool_use", "name" => "Read", "input" => %{"file_path" => "/x/c.exs"}}],
            side
          )
        )

    assert AgentLog.parse(data) == [
             %{"speaker" => "Task", "text" => "Find the config"},
             %{"speaker" => "Agent", "text" => "Found it."},
             %{"speaker" => "Read", "text" => "c.exs", "tool" => true}
           ]
  end
end
