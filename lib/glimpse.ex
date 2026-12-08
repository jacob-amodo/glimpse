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
    * `Glimpse` (this module): the behaviour each glimpse kind implements,
      with a native helper per kind (`native/`). `Glimpse.Kinds` lists them.

  ## The behaviour

  This is the template for new glimpses. A glimpse kind is two things:

    * an Elixir module implementing this behaviour, which validates the
      kind-specific parameters before any window is opened, and
    * a native helper executable (Swift, in `native/`) that draws the window.

  To add a glimpse: implement this behaviour, add the module to
  `Glimpse.Kinds`' default list, and add a helper whose `main.swift`
  calls `GlimpseHost.run` (see `native/ImageGlimpse/main.swift`).

  ## Helper protocol (JSON lines)

  The daemon starts the helper with no arguments and writes one line to its
  stdin:

      {"window": <validated Glimpse.WindowOptions>, "content": <validate/1 result>}

  Later stdin lines are commands; the only one so far is `{"cmd": "close"}`.
  End of stdin (the daemon died) closes the window.

  The helper writes events to stdout, one per line:

      {"event": "ready", "frame": {"x": .., "y": .., "width": .., "height": ..}}
      {"event": "error", "message": "..."}          (then exits non-zero)
      {"event": "closed", "by": "user" | "command"} (then exits 0)

  Frames are in screen points, origin at the top-left of the main screen.
  """

  @typedoc "How the CLI turns a positional argument into a parameter value."
  @type arg_type :: :string | :path | :number

  @doc "Name used in requests and on the command line, e.g. `\"image\"`."
  @callback kind() :: String.t()

  @doc "File name of the native helper in the helper directory, e.g. `\"image-glimpse\"`."
  @callback helper() :: String.t()

  @doc """
  Positional command-line arguments, in order, as `{param_name, type}`.
  `:path` arguments are expanded against the caller's working directory.
  """
  @callback cli_args() :: [{String.t(), arg_type()}]

  @typedoc "`OptionParser` switch types, as given to its `:strict` option."
  @type switch_type :: :boolean | :count | :integer | :float | :string

  @doc "Extra command-line switches for this kind (e.g. `[font_size: :float]`)."
  @callback cli_switches() :: [{atom(), switch_type()}]

  @doc """
  Validates the kind-specific parameters (string keys, as decoded from JSON)
  and returns the map sent to the helper as `"content"`. Rejects unknown keys.
  Must be fast and side-effect free apart from reading files.
  """
  @callback validate(params :: %{optional(String.t()) => term()}) ::
              {:ok, %{optional(String.t()) => term()}} | {:error, String.t()}
end
