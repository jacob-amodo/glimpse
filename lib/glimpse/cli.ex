defmodule Glimpse.CLI do
  @moduledoc """
  The `glimpse` command, the interface Claude uses (through the skill in
  `skill/glimpse`). It is a thin client: it talks to the always-running
  daemon and prints the result as one line of JSON.

      glimpse open image PATH [--x X --y Y --width W --height H --on-top --title T]
      glimpse list
      glimpse act ID ACTION [ARGS...]
      glimpse close ID
      glimpse close --all
      glimpse kinds
      glimpse find WORDS...
      glimpse ping
      glimpse drive login | status | logout

  `kinds` and `find` read `Glimpse.Catalog` and need no daemon; nor does
  `drive`, which signs in to Google Drive (`Glimpse.Google.Login`).
  Exit status 0 on success, 1 on error (with `{"error": "..."}` on stdout).
  """

  alias Glimpse.{Catalog, Client, Http, Kinds, Paths}
  alias Glimpse.Google.{Drive, Login, Token}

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
  def run(["drive" | args]), do: drive(args)

  def run(argv) do
    with {:request, request} <- parse(argv),
         {:ok, result} <- send_request(request) do
      {0, JSON.encode!(result)}
    else
      {:local, result} -> {0, JSON.encode!(result)}
      {:help, text} -> {0, text}
      {:error, message} -> {1, JSON.encode!(%{error: message})}
    end
  end

  # The inbox is read, then acknowledged, so nothing is lost if this process
  # dies while waiting (see Glimpse.Inbox).
  defp send_request(%{"op" => "inbox", "wait_ms" => wait} = request) do
    with {:ok, entries} <- Client.request(request, Paths.socket(), wait + 10_000),
         ids = Enum.map(entries, & &1["id"]),
         {:ok, _acked} <- ack(ids),
         do: {:ok, entries}
  end

  defp send_request(request), do: Client.request(request, Paths.socket())

  defp ack([]), do: {:ok, %{}}
  defp ack(ids), do: Client.request(%{"op" => "inbox_ack", "ids" => ids}, Paths.socket())

  @doc """
  Turns command-line arguments into a `Glimpse.Protocol` request, without
  contacting the daemon. Commands that need no daemon (`kinds`, `find`)
  return their result as `{:local, result}`.
  """
  @spec parse([String.t()]) ::
          {:request, map()} | {:local, term()} | {:help, String.t()} | {:error, String.t()}
  def parse(argv)

  def parse(help) when help in [[], ["help"], ["--help"], ["-h"]], do: {:help, help_text()}
  def parse(["list"]), do: {:request, %{"op" => "list"}}
  def parse(["kinds"]), do: {:local, Catalog.entries()}

  def parse(["find" | words]) do
    with {:ok, entries} <- Catalog.find(Enum.join(words, " ")), do: {:local, entries}
  end

  def parse(["ping"]), do: {:request, %{"op" => "ping"}}

  def parse(["inbox" | args]) do
    case OptionParser.parse(args, strict: [wait: :boolean, timeout: :integer]) do
      {opts, [], []} -> inbox_request(opts)
      _bad -> {:error, "inbox takes --wait and --timeout SECONDS"}
    end
  end

  def parse(["close", "--all"]), do: {:request, %{"op" => "close_all"}}
  def parse(["close", "-" <> _option]), do: {:error, "close takes a window id or --all"}
  def parse(["close", id]), do: {:request, %{"op" => "close", "id" => id}}
  def parse(["close" | _rest]), do: {:error, "close takes a window id or --all"}

  def parse(["open", kind | args]) do
    with {:ok, glimpse} <- Kinds.fetch(kind),
         {:ok, params} <- open_params(glimpse, args) do
      {:request, %{"op" => "open", "kind" => glimpse.name(), "params" => params}}
    end
  end

  def parse(["open"]), do: {:error, "open needs a glimpse: #{kind_names()}"}

  def parse(["act", id, action | args]) do
    with {:ok, glimpse} <- Kinds.fetch(String.replace(id, ~r/-\d+\z/, "")),
         {:ok, {_name, specs, switches}} <- action_spec(glimpse, action),
         {:ok, params} <- params("#{glimpse.name()} #{action}", specs, switches, [], args) do
      {:request, %{"op" => "act", "id" => id, "action" => action, "params" => params}}
    end
  end

  def parse(["act" | _rest]), do: {:error, "act takes a window id and an action"}

  def parse([command | _rest]),
    do: {:error, "unknown command #{inspect(command)}; see `glimpse help`"}

  # Google Drive sign-in runs here, not in the daemon: it needs the browser
  # and stores the refresh token where the daemon reads it.
  defp drive(args) do
    :ok = Http.start()

    result =
      case args do
        ["login"] -> with {:ok, %{email: email}} <- Login.run(), do: {:ok, signed_in(email)}
        ["status"] -> drive_status()
        ["logout"] -> with :ok <- Token.forget(), do: {:ok, %{signed_in: false}}
        _other -> {:error, "drive takes login, status or logout"}
      end

    case result do
      {:ok, json} -> {0, JSON.encode!(json)}
      {:error, message} -> {1, JSON.encode!(%{error: message})}
    end
  end

  defp drive_status do
    if Token.signed_in?() do
      with {:ok, token} <- Token.access_token(),
           {:ok, email} <- Drive.account_email(token),
           do: {:ok, signed_in(email)}
    else
      {:ok, %{signed_in: false}}
    end
  end

  defp signed_in(email), do: %{signed_in: true, email: email}

  # Waits only with --wait: up to --timeout seconds, default an hour.
  defp inbox_request(opts) do
    seconds = Keyword.get(opts, :timeout, 3600)

    cond do
      seconds < 1 -> {:error, "inbox: --timeout must be at least 1 second"}
      opts[:wait] -> {:request, %{"op" => "inbox", "wait_ms" => seconds * 1000}}
      true -> {:request, %{"op" => "inbox", "wait_ms" => 0}}
    end
  end

  defp action_spec(glimpse, action) do
    actions = Catalog.actions(glimpse)

    case List.keyfind(actions, action, 0) do
      nil when actions == [] ->
        {:error, "#{glimpse.name()} windows have no actions"}

      nil ->
        {:error,
         "unknown action #{inspect(action)} for #{glimpse.name()} (known: #{Enum.map_join(actions, ", ", &elem(&1, 0))})"}

      spec ->
        {:ok, spec}
    end
  end

  defp open_params(glimpse, args),
    do: params(glimpse.name(), glimpse.cli_args(), glimpse.cli_switches(), @window_switches, args)

  # Positional arguments and switches as a params map; `what` names the
  # command in errors.
  defp params(what, specs, switches, extra_switches, args) do
    parse_types = Enum.map(switches, fn {key, type} -> {key, option_parser_type(type)} end)

    {options, positional, invalid} =
      OptionParser.parse(args, strict: extra_switches ++ parse_types)

    options = Enum.map(options, &expand_path_switch(&1, switches))

    cond do
      invalid != [] ->
        {:error, "invalid option(s) for #{what}: #{Enum.map_join(invalid, ", ", &elem(&1, 0))}"}

      length(positional) != length(specs) ->
        {:error,
         "#{what} takes #{length(specs)} argument(s): #{Enum.map_join(specs, " ", &elem(&1, 0))}"}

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

  defp option_parser_type(:path), do: :string
  defp option_parser_type(type), do: type

  defp expand_path_switch({key, value}, switches) do
    if Keyword.get(switches, key) == :path, do: {key, Path.expand(value)}, else: {key, value}
  end

  defp convert(:string, raw), do: {:ok, raw}
  defp convert(:path, raw), do: {:ok, Path.expand(raw)}

  defp convert(:url, raw) do
    if raw =~ ~r/^[a-z][a-z0-9+.-]*:/i, do: {:ok, raw}, else: {:ok, Path.expand(raw)}
  end

  defp convert(:number, raw) do
    case Float.parse(raw) do
      {value, ""} -> {:ok, value}
      _other -> :error
    end
  end

  defp kind_names, do: Enum.map_join(Kinds.all(), ", ", & &1.name())

  defp help_text do
    kinds =
      Catalog.entries()
      |> Enum.flat_map(&[&1.usage | Enum.map(&1.actions, fn action -> "  " <> action end)])
      |> Enum.map_join("\n", &"  #{&1}")

    """
    glimpse: show things to the user in borderless windows.

    #{kinds}
      glimpse list               open windows, as JSON
      glimpse act ID ACTION ...  act on an open window (actions are listed by `kinds`)
      glimpse inbox [--wait] [--timeout S]
                                 what the user sent to Claude from windows (selected
                                 text); --wait blocks until something arrives
      glimpse close ID           close one window
      glimpse close --all        close every window
      glimpse kinds              every glimpse: name, description, tags, usage
      glimpse find WORDS         glimpses matching what you want to show, best first
      glimpse ping               check the daemon is running
      glimpse drive login        sign in to Google Drive (opens the browser)
      glimpse drive status       whether signed in, and as whom
      glimpse drive logout       sign out of Google Drive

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
