defmodule Glimpse do
  @moduledoc """
  Glimpses: native windows Claude opens to show the user something, opened,
  listed and closed through the `glimpse` command.

  The pieces, from the outside in:

    * `Glimpse.CLI`: the `glimpse` command (thin client).
    * `Glimpse.Client` and `Glimpse.SocketServer`: JSON lines over a Unix
      socket; `Glimpse.Protocol` defines the requests.
    * `Glimpse.Windows`: open/list/close, one `Glimpse.Window` process per
      window.
    * `Glimpse` (this module): the behaviour each glimpse implements, with a
      native helper per glimpse (`native/`). `Glimpse.Kinds` finds them;
      `Glimpse.Catalog` lists and searches them by name, description and tags.

  ## The behaviour

  This is the template for new glimpses. A glimpse is two things:

    * an Elixir module implementing this behaviour, which describes the
      glimpse (name, description, tags) and validates its parameters before
      any window is opened, and
    * a native helper executable (Swift, in `native/`) that draws the window.

  To add a glimpse: implement this behaviour in a module under
  `lib/glimpse/kinds/` (`Glimpse.Kinds` finds it; nothing else to register),
  add a helper whose `main.swift` calls `GlimpseHost.run` (see
  `native/ImageGlimpse/main.swift`), and list the helper in `mix.exs`
  under `:swift_helpers`. Ship it as its own pull request.

  ## Helper protocol (JSON lines)

  The daemon starts the helper with no arguments and writes one line to its
  stdin:

      {"window": <validated Glimpse.WindowOptions>, "content": <validate/1 result>}

  Later stdin lines are commands: `{"cmd": "close"}`, and those a glimpse's
  `c:act/3` returns (see "Actions").
  End of stdin (the daemon died) closes the window.

  The helper writes events to stdout, one per line:

      {"event": "ready", "frame": {"x": .., "y": .., "width": .., "height": ..}}
      {"event": "error", "message": "..."}          (then exits non-zero)
      {"event": "closed", "by": "user" | "command"} (then exits 0)
      {"event": "send", "text": "...", "items": [i, ...]}
                                                    (text the user sent to Claude;
                                                     goes to Glimpse.Inbox)

  Frames are in screen points, origin at the top-left of the main screen.

  ## Actions

  A glimpse may let Claude act on an open window (`glimpse act ID ACTION`),
  for example to jump to part of a transcript. It lists its actions in
  `c:actions/0` and handles them in `c:act/3`, in the daemon: `act/3` checks
  the parameters against the window's content and returns the command to
  send to the helper and the result to report. Both callbacks are optional;
  a glimpse without them has no actions.

  ## Following

  A glimpse whose content changes while it is open (a session still being
  written) implements `c:follow/1`. The window calls it every second (the
  `:follow_interval_ms` application env) with its current content, keeps
  the content it returns (so actions see it), and sends the commands it
  returns to the helper.
  """

  @typedoc """
  How the CLI turns a positional argument into a parameter value. `:path` is
  expanded against the caller's working directory; `:url` is kept as given if
  it has a scheme (`https:`, `file:`), otherwise expanded like a path.
  """
  @type arg_type :: :string | :path | :url | :number

  @doc """
  Unique name, used on the command line and as a window's `"kind"`: lowercase
  letters, digits and hyphens, starting with a letter, e.g. `"image"`.
  """
  @callback name() :: String.t()

  @doc """
  One or two sentences for Claude: what the glimpse shows and when to use it.
  Searched by `Glimpse.Catalog.find/1`.
  """
  @callback description() :: String.t()

  @doc """
  Lowercase search keywords: what it shows, file types, synonyms Claude might
  search for (e.g. `["photo", "screenshot", "png"]`). At least one; no
  duplicates. Searched by `Glimpse.Catalog.find/1`.
  """
  @callback tags() :: [String.t(), ...]

  @doc "File name of the native helper in the helper directory, e.g. `\"image-glimpse\"`."
  @callback helper() :: String.t()

  @doc """
  Positional command-line arguments, in order, as `{param_name, type}`.
  `:path` arguments are expanded against the caller's working directory.
  """
  @callback cli_args() :: [{String.t(), arg_type()}]

  @typedoc """
  `OptionParser` switch types, as given to its `:strict` option, plus `:path`:
  a string expanded against the caller's working directory.
  """
  @type switch_type :: :boolean | :count | :integer | :float | :string | :path

  @doc "Extra command-line switches for this glimpse (e.g. `[font_size: :float]`)."
  @callback cli_switches() :: [{atom(), switch_type()}]

  @typedoc """
  An action: its name, positional arguments and switches, read by the CLI
  like `c:cli_args/0` and `c:cli_switches/0`.
  """
  @type action_spec :: {String.t(), [{String.t(), arg_type()}], [{atom(), switch_type()}]}

  @doc "Actions on an open window, e.g. `[{\"goto\", [], [line: :integer]}]`."
  @callback actions() :: [action_spec()]

  @doc """
  Handles `action` with its parameters (string keys) for a window showing
  `content` (the map `c:validate/1` returned). Returns the command for the
  helper (a JSON object with a `"cmd"` key) and the result to report, or an
  error. Must be fast and side-effect free.
  """
  @callback act(action :: String.t(), params :: map(), content :: map()) ::
              {:ok, command :: %{required(String.t()) => term()}, result :: map()}
              | {:error, String.t()}

  @doc """
  Brings `content` up to date with its source. Returns the new content and
  the commands that update the helper (`[]` if nothing changed). Called in
  the window's process; keep it quick.
  """
  @callback follow(content :: map()) :: {:ok, content :: map(), [map()]}

  @optional_callbacks actions: 0, act: 3, follow: 1

  @doc """
  Validates the kind-specific parameters (string keys, as decoded from JSON)
  and returns the map sent to the helper as `"content"`. Rejects unknown keys.
  Must be fast and side-effect free apart from reading files.
  """
  @callback validate(params :: %{optional(String.t()) => term()}) ::
              {:ok, %{optional(String.t()) => term()}} | {:error, String.t()}
end
