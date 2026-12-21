defmodule Glimpse.Agenda do
  @moduledoc """
  Reads a day's agenda from JSON, as Claude writes it from a calendar
  connector:

      {"date": "2026-12-21",
       "events": [
         {"title": "Standup", "start": "2026-12-21T10:00:00Z", "end": "2026-12-21T10:15:00Z",
          "people": ["Amanda Matthes", "Gwilym Rowbottom"], "location": "DH-3-MR8",
          "status": "accepted"},
         {"title": "Holiday", "start": "2026-12-21"}
       ]}

  `"start"` and `"end"` are ISO 8601 date-times with an offset (or `Z`), or
  dates for an all-day event; `"end"`, `"people"`, `"location"` and
  `"status"` (`accepted`, `tentative`, `declined`, `needsAction`) are
  optional. Events are returned all-day first, then by start time.
  """

  @statuses ~w(accepted tentative declined needsAction)
  @max_events 200
  @event_keys ~w(title start end people location status)

  @type event :: %{String.t() => term()}

  @doc """
  The day and its events from decoded JSON: `{:ok, %{"date" => iso_date,
  "events" => [event]}}`, each event with `"title"`, `"start"`, `"end"`
  (`nil` if not given), `"all_day"`, `"people"` (a list), `"location"` and
  `"status"` (`nil` if not given), or `{:error, message}`.

      iex> {:ok, agenda} = Glimpse.Agenda.parse(%{"date" => "2026-12-21", "events" => [
      ...>   %{"title" => "B", "start" => "2026-12-21T11:00:00Z"},
      ...>   %{"title" => "A", "start" => "2026-12-21T09:00:00+01:00", "people" => ["Ann"]}]})
      iex> Enum.map(agenda["events"], & &1["title"])
      ["A", "B"]
  """
  @spec parse(term()) :: {:ok, %{String.t() => term()}} | {:error, String.t()}
  def parse(%{"date" => date, "events" => events}) when is_binary(date) and is_list(events) do
    with {:ok, _date} <- day(date),
         :ok <- count(events),
         {:ok, events} <- each(events) do
      sorted = events |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))
      {:ok, %{"date" => date, "events" => sorted}}
    end
  end

  def parse(_other),
    do: {:error, ~s(expected {"date": "YYYY-MM-DD", "events": [...]})}

  defp day(date) do
    case Date.from_iso8601(date) do
      {:ok, day} -> {:ok, day}
      {:error, _reason} -> {:error, "date must be YYYY-MM-DD, got #{inspect(date)}"}
    end
  end

  defp count(events) when length(events) <= @max_events, do: :ok
  defp count(_events), do: {:error, "at most #{@max_events} events"}

  defp each(events) do
    events
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {event, n}, {:ok, acc} ->
      case event(event) do
        {:ok, parsed} -> {:cont, {:ok, [parsed | acc]}}
        {:error, message} -> {:halt, {:error, "event #{n}: #{message}"}}
      end
    end)
    |> case do
      {:ok, parsed} -> {:ok, Enum.reverse(parsed)}
      error -> error
    end
  end

  defp event(%{"title" => title, "start" => start} = event) when is_binary(title) do
    with :ok <- keys(event),
         :ok <- title(title),
         {:ok, start_at} <- time(start, "start"),
         {:ok, end_at} <- optional_time(event["end"]),
         :ok <- same_kind(start_at, end_at),
         {:ok, people} <- people(Map.get(event, "people", [])),
         {:ok, location} <- location(event["location"]),
         {:ok, status} <- status(event["status"]) do
      {:ok,
       {order(start_at),
        %{
          "title" => String.trim(title),
          "start" => start,
          "end" => event["end"],
          "all_day" => match?(%Date{}, start_at),
          "people" => people,
          "location" => location,
          "status" => status
        }}}
    end
  end

  defp event(_other), do: {:error, "needs a title and a start"}

  defp keys(event) do
    case Map.keys(event) -- @event_keys do
      [] -> :ok
      extra -> {:error, "unknown keys #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp title(title) do
    if String.trim(title) != "" and String.length(title) <= 200,
      do: :ok,
      else: {:error, "title must be 1 to 200 characters"}
  end

  defp time(value, name) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} ->
        {:ok, datetime}

      {:error, _reason} ->
        case Date.from_iso8601(value) do
          {:ok, date} -> {:ok, date}
          {:error, _reason} -> {:error, "#{name} must be a date-time with an offset, or a date"}
        end
    end
  end

  defp time(_value, name), do: {:error, "#{name} must be a string"}

  defp optional_time(nil), do: {:ok, nil}
  defp optional_time(value), do: time(value, "end")

  defp same_kind(_start, nil), do: :ok
  defp same_kind(%Date{}, %Date{}), do: :ok

  defp same_kind(%DateTime{} = start, %DateTime{} = finish) do
    if DateTime.compare(finish, start) == :lt,
      do: {:error, "end is before start"},
      else: :ok
  end

  defp same_kind(_start, _finish),
    do: {:error, "start and end must both be dates or both date-times"}

  defp people(people) when is_list(people) and length(people) <= 500 do
    if Enum.all?(people, &(is_binary(&1) and String.trim(&1) != "")),
      do: {:ok, Enum.map(people, &String.trim/1)},
      else: {:error, "people must be names"}
  end

  defp people(_people), do: {:error, "people must be a list of at most 500 names"}

  defp location(nil), do: {:ok, nil}
  defp location(location) when is_binary(location), do: {:ok, blank_nil(String.trim(location))}
  defp location(_location), do: {:error, "location must be text"}

  defp blank_nil(""), do: nil
  defp blank_nil(text), do: text

  defp status(nil), do: {:ok, nil}
  defp status(status) when status in @statuses, do: {:ok, status}

  defp status(status),
    do: {:error, "status is one of #{Enum.join(@statuses, ", ")}, got #{inspect(status)}"}

  # All-day events first, then by start time.
  defp order(%Date{} = date), do: {0, Date.to_gregorian_days(date)}
  defp order(%DateTime{} = datetime), do: {1, DateTime.to_unix(datetime, :microsecond)}
end
