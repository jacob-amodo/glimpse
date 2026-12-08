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

  alias ClaudeDisplay.{Client, Displays, Paths}

  @window_switches [
    x: :float,
    y: :float,
    width: :float,
    height: :float,
    on_top: :boolean,
    title: :string
  ]

  @doc "Escript entry point: runs `run/1`, prints its output and halts."
  @spec main([String.t()]) :: no_return()
  def main(argv) do
    {status, output} = run(argv)
    IO.puts(output)
    System.halt(status)
  end

  @doc "Runs a command against the daemon; returns `{exit_status, output}`."
  @spec run([String.t()]) :: {0 | 1, String.t()}
  def run(argv) do
    with {:request, request} <- parse(argv),
         {:ok, result} <- Client.request(request, Paths.socket()) do
      {0, JSON.encode!(result)}
    else
      {:help, text} -> {0, text}
      {:error, message} -> {1, JSON.encode!(%{error: message})}
    end
  end

  @doc """
  Turns command-line arguments into a `ClaudeDisplay.Protocol` request,
  without contacting the daemon.
  """
  @spec parse([String.t()]) :: {:request, map()} | {:help, String.t()} | {:error, String.t()}
  def parse(argv)

  def parse(help) when help in [[], ["help"], ["--help"], ["-h"]], do: {:help, help_text()}
  def parse(["list"]), do: {:request, %{"op" => "list"}}
  def parse(["kinds"]), do: {:request, %{"op" => "kinds"}}
  def parse(["ping"]), do: {:request, %{"op" => "ping"}}
  def parse(["close", "--all"]), do: {:request, %{"op" => "close_all"}}
  def parse(["close", "-" <> _option]), do: {:error, "close takes a window id or --all"}
  def parse(["close", id]), do: {:request, %{"op" => "close", "id" => id}}
  def parse(["close" | _rest]), do: {:error, "close takes a window id or --all"}

  def parse(["open", kind | args]) do
    with {:ok, display} <- Displays.fetch(kind),
         {:ok, params} <- open_params(display, args) do
      {:request, %{"op" => "open", "kind" => kind, "params" => params}}
    end
  end

  def parse(["open"]), do: {:error, "open needs a display kind: #{kind_names()}"}

  def parse([command | _rest]),
    do: {:error, "unknown command #{inspect(command)}; see `claude-display help`"}

  defp open_params(display, args) do
    {options, positional, invalid} =
      OptionParser.parse(args, strict: @window_switches ++ display.cli_switches())

    specs = display.cli_args()

    cond do
      invalid != [] ->
        {:error,
         "invalid option(s) for #{display.kind()}: #{Enum.map_join(invalid, ", ", &elem(&1, 0))}"}

      length(positional) != length(specs) ->
        {:error,
         "#{display.kind()} takes #{length(specs)} argument(s): #{Enum.map_join(specs, " ", &elem(&1, 0))}"}

      true ->
        with {:ok, values} <- convert_args(specs, positional) do
          {:ok,
           Map.merge(
             Map.new(options, fn {key, value} -> {Atom.to_string(key), value} end),
             values
           )}
        end
    end
  end

  defp convert_args(specs, positional) do
    specs
    |> Enum.zip(positional)
    |> Enum.reduce_while({:ok, %{}}, fn {{name, type}, raw}, {:ok, acc} ->
      case convert(type, raw) do
        {:ok, value} -> {:cont, {:ok, Map.put(acc, name, value)}}
        :error -> {:halt, {:error, "#{name}: expected a #{type}, got #{inspect(raw)}"}}
      end
    end)
  end

  defp convert(:string, raw), do: {:ok, raw}
  defp convert(:path, raw), do: {:ok, Path.expand(raw)}

  defp convert(:number, raw) do
    case Float.parse(raw) do
      {value, ""} -> {:ok, value}
      _other -> :error
    end
  end

  defp usage_args(display),
    do: Enum.map_join(display.cli_args(), " ", fn {name, _type} -> String.upcase(name) end)

  defp kind_names, do: Enum.map_join(Displays.all(), ", ", & &1.kind())

  defp help_text do
    kinds =
      Enum.map_join(
        Displays.all(),
        "\n",
        &"  claude-display open #{&1.kind()} #{usage_args(&1)} [window options]"
      )

    """
    claude-display: show things to the user in borderless windows.

    #{kinds}
      claude-display list               open windows, as JSON
      claude-display close ID           close one window
      claude-display close --all        close every window
      claude-display kinds              display kinds and their arguments
      claude-display ping               check the daemon is running

    Window options (screen points, origin top-left of the main screen):
      --x N --y N           top-left corner (default: centred)
      --width N --height N  size (default: natural size, at most 80 % of the screen;
                            give one to keep the aspect ratio)
      --on-top              float above other windows
      --title TEXT          label shown in `list`

    Output is one line of JSON. Exit status 1 means {"error": "..."}.
    The user can also close a window from its right-click menu.\
    """
  end
end
