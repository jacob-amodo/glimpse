defmodule Glimpse.Kinds.Email do
  @moduledoc """
  Email glimpse: one email in the transcript glimpse's style. A slightly
  translucent dark panel about ten words wide; at the top, fixed, the
  subject in white with the sender and date below it; under them the body,
  scrolled a whole line at a time, the bottom line white and larger,
  earlier lines fading to grey. Paragraphs are separated by a blank line.
  It opens with the body's first lines filling the panel.

  Parameters:

    * `"path"` (required): absolute path to a UTF-8 text file with Subject,
      From and Date header lines, a blank line and the body; see
      `Glimpse.Email`.
    * `"lines"`: body lines visible, 3 to 60, default 15.
    * `"size"`: font size of the current line in points, 10 to 72,
      default 20.

  Content sent to the helper: `"subject"`, `"sender"` and `"address"`
  (either may be null), `"date"` (ISO 8601 when it could be read, else the
  header as written, or null), `"paragraphs"`, `"lines"` and `"size"`.

  ## Actions

  `Glimpse.TextNav`'s, over paragraphs (numbered from 1):
  `goto --paragraph N | --fraction F`, `find TEXT [--match K]`, `unmark`.
  """

  @behaviour Glimpse

  alias Glimpse.{Email, TextNav}

  @keys ~w(path lines size)
  @max_bytes 5_000_000
  @default_lines 15
  @default_size 20.0

  @impl true
  def name, do: "email"

  @impl true
  def description,
    do:
      "Shows one email (saved as a text file with Subject, From and Date lines, e.g. " <>
        "from the Gmail connector) in a translucent window: subject, sender and date " <>
        "at the top, the body below, scrolled line by line."

  @impl true
  def tags, do: ~w(email mail message gmail inbox letter newsletter)

  @impl true
  def helper, do: "email-glimpse"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: [lines: :integer, size: :float]

  @impl true
  def actions, do: TextNav.actions("paragraph")

  @impl true
  def act(action, params, %{"paragraphs" => paragraphs}),
    do: TextNav.act(action, params, paragraphs, "paragraph", "email")

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- no_extra_keys(params),
         :ok <- absolute(path),
         {:ok, text} <- read(path),
         {:ok, email} <- parse(text, path),
         {:ok, lines} <- lines(Map.get(params, "lines", @default_lines)),
         {:ok, size} <- size(Map.get(params, "size", @default_size)) do
      {:ok,
       %{
         "subject" => email.subject,
         "sender" => email.sender,
         "address" => email.address,
         "date" => date(email.date),
         "paragraphs" => email.paragraphs,
         "lines" => lines,
         "size" => size
       }}
    end
  end

  def validate(_params), do: {:error, "email: path is required (a text file)"}

  defp no_extra_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "email: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp absolute(path) do
    if Path.type(path) == :absolute,
      do: :ok,
      else: {:error, "email: path must be absolute, got #{path}"}
  end

  defp read(path) do
    with {:ok, %File.Stat{type: :regular, size: size}} <- File.stat(path),
         true <- size <= @max_bytes,
         {:ok, text} <- File.read(path),
         true <- String.valid?(text) do
      {:ok, text}
    else
      {:ok, %File.Stat{}} -> {:error, "email: not a regular file: #{path}"}
      false -> {:error, "email: #{path} is not UTF-8 text under 5 MB"}
      {:error, reason} -> {:error, "email: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp parse(text, path) do
    case Email.parse(text) do
      {:ok, %{paragraphs: []}} -> {:error, "email: no body in #{path}"}
      {:ok, email} -> {:ok, email}
      {:error, message} -> {:error, "email: #{path}: #{message}"}
    end
  end

  defp date(%DateTime{} = datetime), do: DateTime.to_iso8601(datetime)
  defp date(other), do: other

  defp lines(value) when is_integer(value) and value in 3..60, do: {:ok, value}

  defp lines(value),
    do: {:error, "email: lines must be a whole number from 3 to 60, got #{inspect(value)}"}

  defp size(value) when is_number(value) and value >= 10 and value <= 72, do: {:ok, value / 1}
  defp size(value), do: {:error, "email: size must be 10 to 72 points, got #{inspect(value)}"}
end
