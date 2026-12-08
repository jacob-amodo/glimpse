defmodule ClaudeDisplay.CLI do
  @moduledoc """
  The `claude-display` command, the interface Claude uses (through the skill in
  `skill/claude-display`). It is a thin client: it talks to the always-running
  daemon and prints the result as one line of JSON.

      claude-display open image PATH [--x X --y Y --width W --height H --on-top --title T]
      claude-display list
      claude-display close ID
      claude-display close --all
      claude-display kinds
      claude-display ping

  Exit status 0 on success, 1 on error (with `{"error": "..."}` on stdout).
  """

  @doc "Escript entry point: runs `run/1`, prints its output and halts."
  @spec main([String.t()]) :: no_return()
  def main(_argv), do: raise("not implemented")

  @doc "Runs a command against the daemon; returns `{exit_status, output}`."
  @spec run([String.t()]) :: {0 | 1, String.t()}
  def run(_argv), do: raise("not implemented")

  @doc """
  Turns command-line arguments into a `ClaudeDisplay.Protocol` request,
  without contacting the daemon.
  """
  @spec parse([String.t()]) :: {:request, map()} | {:help, String.t()} | {:error, String.t()}
  def parse(_argv), do: raise("not implemented")
end
