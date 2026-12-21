defmodule Glimpse.Kinds.AgendaTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Agenda

  @moduletag :tmp_dir

  defp file(dir, contents) do
    path = Path.join(dir, "day-#{System.unique_integer([:positive])}.json")
    File.write!(path, contents)
    path
  end

  test "reads a day from a JSON file", %{tmp_dir: dir} do
    path =
      file(
        dir,
        ~s({"date": "2026-12-21", "events": [{"title": "A", "start": "2026-12-21T10:00:00Z"}]})
      )

    assert {:ok, %{"date" => "2026-12-21", "events" => [%{"title" => "A"}]}} =
             Agenda.validate(%{"path" => path})
  end

  test "rejects bad files and parameters", %{tmp_dir: dir} do
    for {params, expected} <- [
          {%{}, "path is required"},
          {%{"path" => "day.json"}, "absolute"},
          {%{"path" => Path.join(dir, "gone.json")}, "cannot read"},
          {%{"path" => dir}, "not a regular file"},
          {%{"path" => file(dir, "{")}, "not valid JSON"},
          {%{"path" => file(dir, ~s({"date": "x", "events": []}))}, "date must be"},
          {%{"path" => file(dir, "{}"), "size" => 2}, "unknown parameters"}
        ] do
      assert {:error, "agenda: " <> message} = Agenda.validate(params)
      assert message =~ expected
    end
  end

  test "focus" do
    content = %{"events" => [%{}, %{}]}

    assert Agenda.act("focus", %{"event" => 2}, content) ==
             {:ok, %{"cmd" => "focus", "event" => 2}, %{"event" => 2}}

    assert {:ok, _, _} = Agenda.act("focus", %{"event" => 0}, content)

    assert {:error, "agenda: event is 0 to 2" <> _} =
             Agenda.act("focus", %{"event" => 3}, content)

    assert {:error, _} = Agenda.act("focus", %{}, content)
    assert {:error, "agenda: unknown action" <> _} = Agenda.act("next", %{}, content)
  end
end
