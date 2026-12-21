defmodule Glimpse.Kinds.Agenda do
  @moduledoc """
  Agenda glimpse: a day's events on a vertical line, on the frosted panel.
  The day is the title; all-day events sit under it; each timed event is a
  dot on the line with its time on the left, its title on the right and,
  below the title, its location and people. Past events fade, the current
  one is lit, and on today a "now" mark sits on the line. Declined events
  are struck through.

  Parameters (string keys):

    * `"path"` (required): absolute path to a JSON file, as Claude writes it
      from a calendar connector; see `Glimpse.Agenda` for the format.

  Content sent to the helper: `"date"` and `"events"` as `Glimpse.Agenda`
  returns them. The helper shows times in the Mac's time zone.

  ## Actions

    * `focus N`: `{"cmd": "focus", "event": N}`; highlights the Nth event
      (from 1, in the order shown) and scrolls to it; `focus 0` clears it.
  """

  @behaviour Glimpse

  alias Glimpse.Agenda

  @max_bytes 2_000_000

  @impl true
  def name, do: "agenda"

  @impl true
  def description,
    do:
      "Shows a day's calendar (saved as JSON, e.g. from the Google Calendar connector) as " <>
        "a vertical timeline: each event's time and title, with location and people below."

  @impl true
  def tags,
    do: ~w(agenda calendar day schedule events meetings timeline today diary planner google)

  @impl true
  def helper, do: "agenda-glimpse"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: []

  @impl true
  def actions, do: [{"focus", [{"event", :integer}], []}]

  @impl true
  def act("focus", %{"event" => n} = params, %{"events" => events})
      when map_size(params) == 1 and is_integer(n) do
    if n in 0..length(events),
      do: {:ok, %{"cmd" => "focus", "event" => n}, %{"event" => n}},
      else: {:error, "agenda: event is 0 to #{length(events)}, got #{n}"}
  end

  def act("focus", _params, _content), do: {:error, "agenda: focus needs an event number"}
  def act(action, _params, _content), do: {:error, "agenda: unknown action #{inspect(action)}"}

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) and map_size(params) == 1 do
    with :ok <- absolute(path),
         {:ok, json} <- read(path),
         {:ok, data} <- decode(json, path) do
      case Agenda.parse(data) do
        {:ok, agenda} -> {:ok, agenda}
        {:error, message} -> {:error, "agenda: #{path}: #{message}"}
      end
    end
  end

  def validate(%{"path" => path} = params) when is_binary(path),
    do:
      {:error,
       "agenda: unknown parameters #{Enum.map_join(Map.keys(params) -- ["path"], ", ", &inspect/1)}"}

  def validate(_params), do: {:error, "agenda: path is required (a JSON file)"}

  defp absolute(path) do
    if Path.type(path) == :absolute,
      do: :ok,
      else: {:error, "agenda: path must be absolute, got #{path}"}
  end

  defp read(path) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular, size: size}} when size <= @max_bytes ->
        with {:error, reason} <- File.read(path),
             do: {:error, "agenda: cannot read #{path}: #{:file.format_error(reason)}"}

      {:ok, %File.Stat{type: :regular}} ->
        {:error, "agenda: #{path} is over 2 MB"}

      {:ok, %File.Stat{}} ->
        {:error, "agenda: not a regular file: #{path}"}

      {:error, reason} ->
        {:error, "agenda: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp decode(json, path) do
    case JSON.decode(json) do
      {:ok, data} -> {:ok, data}
      {:error, _reason} -> {:error, "agenda: #{path} is not valid JSON"}
    end
  end
end
