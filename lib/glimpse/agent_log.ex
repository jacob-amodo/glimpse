defmodule Glimpse.AgentLog do
  @moduledoc """
  Reads a Claude Code session transcript (`~/.claude/projects/*/<session>.jsonl`,
  one JSON object per line) into utterances for the transcript view.

  Kept: the user's prompts (speaker `"You"`), Claude's replies (`"Claude"`)
  and Claude's tool calls (speaker the tool's name, text a short summary such
  as a Bash command's description or an edited file's name, and `"tool" =>
  true` so the view can draw them quietly). Bookkeeping calls (task lists,
  tool loading, stopping tasks) are left out. Subagents write
  their own files (`<session>/subagents/agent-*.jsonl`, every line a
  "sidechain"); there the brief and later messages from the main agent are
  `"Task"` and the subagent's replies `"Agent"`.

  Prompts and replies are Markdown: their `"text"` is the plain text (blocks
  separated by `"\n"`) and, when there is any markup, `"runs"` holds it
  styled (`Glimpse.Markdown`), with relative links expanded against the
  session's working folder. Dropped: thinking, tool
  results, meta lines, compaction summaries, bookkeeping lines, and tagged
  blocks in prompts such as `<system-reminder>`. Text is put on one line, without Markdown emphasis or
  code marks, and cut at #{2000} characters.
  """

  alias Glimpse.Markdown

  @type utterance :: %{required(String.t()) => String.t() | nil | true | [Glimpse.Markdown.run()]}

  @max_chars 2000
  @summary_keys ~w(description file_path path notebook_path pattern query url command prompt skill subject title)
  @bookkeeping ~w(update_plan wrap_up mark_chapter bind_pr ToolSearch TaskStop TodoWrite
                  TaskCreate TaskUpdate TaskList TaskGet)
  @tagged_block ~r/<([a-z][a-z0-9_-]*)\b[^>]*>.*?<\/\1>/s

  @doc """
  Reads the complete lines of `path` from byte `offset` and returns their
  utterances and the offset after the last complete line, so the next read
  continues there. A line still being written is left for the next read.
  """
  @spec read(Path.t(), non_neg_integer()) ::
          {:ok, [utterance()], non_neg_integer()} | {:error, String.t()}
  def read(path, offset) do
    with {:ok, file} <- File.open(path, [:read, :binary]),
         data <- read_from(file, offset) do
      complete =
        case :binary.matches(data, "\n") do
          [] -> ""
          matches -> binary_part(data, 0, elem(List.last(matches), 0) + 1)
        end

      {:ok, parse(complete), offset + byte_size(complete)}
    else
      {:error, reason} -> {:error, "cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp read_from(file, offset) do
    {:ok, _position} = :file.position(file, offset)

    case IO.binread(file, :eof) do
      data when is_binary(data) -> data
      _eof_or_error -> ""
    end
  after
    File.close(file)
  end

  @doc "Utterances of JSON lines (bad or irrelevant lines are skipped)."
  @spec parse(binary()) :: [utterance()]
  def parse(data) do
    data
    |> String.split("\n", trim: true)
    |> Enum.filter(&(&1 =~ ~s("type":"user") or &1 =~ ~s("type":"assistant")))
    |> Enum.flat_map(fn line ->
      case JSON.decode(line) do
        {:ok, %{} = entry} -> utterances(entry)
        _bad -> []
      end
    end)
  end

  @doc "Utterances of one transcript entry (a decoded line)."
  @spec utterances(map()) :: [utterance()]
  def utterances(%{"isMeta" => true}), do: []
  def utterances(%{"isCompactSummary" => true}), do: []

  def utterances(%{"type" => "user", "message" => %{"content" => content}} = entry),
    do: content |> blocks() |> Enum.flat_map(&user_block(&1, speakers(entry), cwd(entry)))

  def utterances(%{"type" => "assistant", "message" => %{"content" => content}} = entry),
    do: content |> blocks() |> Enum.flat_map(&assistant_block(&1, speakers(entry), cwd(entry)))

  def utterances(_entry), do: []

  # Who prompts and who answers: you and Claude, or in a subagent's file the
  # main agent's task and the subagent.
  defp speakers(%{"isSidechain" => true}), do: {"Task", "Agent"}
  defp speakers(_entry), do: {"You", "Claude"}

  defp cwd(%{"cwd" => cwd}) when is_binary(cwd), do: cwd
  defp cwd(_entry), do: nil

  defp blocks(text) when is_binary(text), do: [%{"type" => "text", "text" => text}]
  defp blocks(list) when is_list(list), do: Enum.filter(list, &is_map/1)
  defp blocks(_other), do: []

  defp user_block(%{"type" => "text", "text" => text}, {prompter, _answerer}, cwd)
       when is_binary(text),
       do: text |> String.replace(@tagged_block, " ") |> said(prompter, cwd)

  defp user_block(_tool_result_or_image, _speakers, _cwd), do: []

  defp assistant_block(%{"type" => "text", "text" => text}, {_prompter, answerer}, cwd)
       when is_binary(text),
       do: said(text, answerer, cwd)

  defp assistant_block(%{"type" => "tool_use", "name" => name} = block, _speakers, _cwd)
       when is_binary(name) do
    tool = name |> String.split("__") |> List.last()

    if tool in @bookkeeping do
      []
    else
      case summary(Map.get(block, "input")) do
        "" -> [%{"speaker" => nil, "text" => tool, "tool" => true}]
        summary -> [%{"speaker" => tool, "text" => summary, "tool" => true}]
      end
    end
  end

  defp assistant_block(_thinking_or_other, _speakers, _cwd), do: []

  # A prompt or reply: Markdown to plain text, and runs if there is markup.
  defp said(markdown, speaker, cwd) do
    runs = markdown |> Markdown.runs(base: cwd) |> Markdown.truncate(@max_chars)

    case Markdown.text(runs) do
      "" ->
        []

      text ->
        plain? =
          Enum.all?(runs, &(not Map.has_key?(&1, "style"))) and not String.contains?(text, "\n")

        utterance = %{"speaker" => speaker, "text" => text}
        [if(plain?, do: utterance, else: Map.put(utterance, "runs", runs))]
    end
  end

  # The first useful input field: a description, a file's name, a query...
  defp summary(%{} = input) do
    Enum.find_value(@summary_keys, "", fn key ->
      case input[key] do
        value when is_binary(value) and value != "" -> key |> summarise(value) |> clean()
        _missing -> nil
      end
    end)
  end

  defp summary(_input), do: ""

  defp summarise(key, value) when key in ~w(file_path path notebook_path),
    do: Path.basename(value)

  defp summarise("command", value), do: value |> String.split("\n") |> hd()
  defp summarise(_key, value), do: value

  defp clean(text) do
    text = text |> String.replace(~r/\*\*|`/, "") |> String.split() |> Enum.join(" ")

    if String.length(text) > @max_chars,
      do: String.slice(text, 0, @max_chars) <> " …",
      else: text
  end
end
