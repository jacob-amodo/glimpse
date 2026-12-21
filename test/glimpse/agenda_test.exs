defmodule Glimpse.AgendaTest do
  use ExUnit.Case, async: true
  doctest Glimpse.Agenda

  alias Glimpse.Agenda

  test "keeps every field, all-day first, then by start" do
    {:ok, agenda} =
      Agenda.parse(%{
        "date" => "2026-12-21",
        "events" => [
          %{
            "title" => " Late ",
            "start" => "2026-12-21T15:00:00Z",
            "end" => "2026-12-21T16:00:00Z",
            "people" => [" Ann "],
            "location" => " Room 1 ",
            "status" => "declined"
          },
          %{"title" => "Holiday", "start" => "2026-12-21", "end" => "2026-12-22"}
        ]
      })

    assert [holiday, late] = agenda["events"]
    assert holiday["all_day"] and holiday["people"] == [] and holiday["status"] == nil

    assert late == %{
             "title" => "Late",
             "start" => "2026-12-21T15:00:00Z",
             "end" => "2026-12-21T16:00:00Z",
             "all_day" => false,
             "people" => ["Ann"],
             "location" => "Room 1",
             "status" => "declined"
           }
  end

  test "rejects bad agendas" do
    event = %{"title" => "A", "start" => "2026-12-21T10:00:00Z"}

    for {data, expected} <- [
          {[], "expected"},
          {%{"date" => "21/12", "events" => []}, "date must be"},
          {%{"date" => "2026-12-21", "events" => [%{"title" => "A"}]}, "event 1: needs a title"},
          {%{"date" => "2026-12-21", "events" => [Map.put(event, "colour", "red")]},
           "unknown keys"},
          {%{"date" => "2026-12-21", "events" => [%{event | "title" => " "}]}, "title must be"},
          {%{"date" => "2026-12-21", "events" => [%{event | "start" => "10:00"}]},
           "start must be"},
          {%{"date" => "2026-12-21", "events" => [Map.put(event, "end", "2026-12-21T09:00:00Z")]},
           "end is before start"},
          {%{"date" => "2026-12-21", "events" => [Map.put(event, "end", "2026-12-22")]}, "both"},
          {%{"date" => "2026-12-21", "events" => [Map.put(event, "people", "Ann")]}, "people"},
          {%{"date" => "2026-12-21", "events" => [Map.put(event, "status", "maybe")]}, "status"},
          {%{"date" => "2026-12-21", "events" => List.duplicate(event, 201)}, "at most 200"}
        ] do
      assert {:error, message} = Agenda.parse(data)
      assert message =~ expected
    end
  end
end
