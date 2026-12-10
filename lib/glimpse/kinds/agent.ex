defmodule Glimpse.Kinds.Agent do
  @moduledoc """
  Agent glimpse: a Claude Code session, read like the transcript glimpse and
  followed live. Your prompts, Claude's replies and its tool calls are the
  utterances (see `Glimpse.AgentLog`); it opens at the latest one and, while
  open, adds new ones as the session writes them, moving along with them if
  the newest line was showing.

  Parameters:

    * `"path"` (required): absolute path to the session's `.jsonl` file,
      under `~/.claude/projects/`.
    * `"lines"`, `"size"`: as for `Glimpse.Kinds.Transcript`.

  It uses the transcript helper. Content: `"utterances"`, `"lines"`,
  `"size"`, `"start" => "end"`, `"input" => true` (an input line for
  messages to Claude; a sent message shows at once as a `You` line, since
  the session itself records it only as tool output), and `"path"` and `"offset"` (bytes read) for following. New utterances go to the helper as
  `{"cmd": "append", "utterances": [...]}`.

  ## Actions

  The transcript glimpse's: `goto --utterance N | --fraction F`,
  `find TEXT [--match K]`, `unmark`.
  """

  @behaviour Glimpse

  alias Glimpse.{AgentLog, TextNav}
  alias Glimpse.Kinds.Transcript

  @keys ~w(path lines size)

  @impl true
  def name, do: "agent"

  @impl true
  def description,
    do:
      "Shows a Claude Code session (its .jsonl transcript): prompts, replies and tool " <>
        "calls, scrolled line by line like the transcript glimpse, and followed live."

  @impl true
  def tags, do: ~w(agent claude session conversation chat log live code transcript)

  @impl true
  def helper, do: "transcript-glimpse"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: [lines: :integer, size: :float]

  @impl true
  def actions, do: TextNav.actions("utterance")

  @impl true
  def act(action, params, content) do
    case Transcript.act(action, params, content) do
      {:error, "transcript: " <> message} -> {:error, "agent: " <> message}
      result -> result
    end
  end

  @impl true
  def follow(%{"path" => path, "offset" => offset} = content) do
    case AgentLog.read(path, offset) do
      {:ok, [], _offset} ->
        {:ok, content, []}

      {:ok, new, offset} ->
        {:ok, %{content | "utterances" => content["utterances"] ++ new, "offset" => offset},
         [%{"cmd" => "append", "utterances" => new}]}

      {:error, _message} ->
        {:ok, content, []}
    end
  end

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- no_extra_keys(params),
         :ok <- session_file(path),
         {:ok, utterances, offset} <- read(path),
         {:ok, transcript} <- Transcript.check_view(params, "agent") do
      {:ok,
       Map.merge(transcript, %{
         "utterances" => utterances,
         "start" => "end",
         "input" => true,
         "path" => path,
         "offset" => offset
       })}
    end
  end

  def validate(_params), do: {:error, "agent: path is required (a session's .jsonl file)"}

  defp no_extra_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "agent: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp session_file(path) do
    cond do
      Path.type(path) != :absolute ->
        {:error, "agent: path must be absolute, got #{path}"}

      Path.extname(path) != ".jsonl" ->
        {:error, "agent: not a session transcript (.jsonl): #{path}"}

      not File.regular?(path) ->
        {:error, "agent: no such file: #{path}"}

      true ->
        :ok
    end
  end

  defp read(path) do
    case AgentLog.read(path, 0) do
      {:ok, utterances, offset} -> {:ok, utterances, offset}
      {:error, message} -> {:error, "agent: #{message}"}
    end
  end
end
