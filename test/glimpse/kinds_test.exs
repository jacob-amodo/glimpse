defmodule Glimpse.KindsTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds

  defmodule Bad do
    @moduledoc false
    # Metadata read from the process dictionary, so each test can break one field.
    def name, do: Process.get(:name, "bad")
    def description, do: Process.get(:description, "Shows nothing.")
    def tags, do: Process.get(:tags, ["nothing"])
  end

  test "finds every module that implements Glimpse, sorted by name" do
    assert Kinds.all() == [
             Glimpse.Kinds.Agenda,
             Glimpse.Kinds.Agent,
             Glimpse.Kinds.Drawing,
             Glimpse.Kinds.Email,
             Glimpse.Test.FakeGlimpse,
             Glimpse.Kinds.Image,
             Glimpse.Kinds.Map,
             Glimpse.Kinds.Model,
             Glimpse.Kinds.Transcript,
             Glimpse.Kinds.Video,
             Glimpse.Kinds.Vim,
             Glimpse.Kinds.Web
           ]
  end

  test "fetches a glimpse by name" do
    assert Kinds.fetch("image") == {:ok, Glimpse.Kinds.Image}
  end

  test "unknown name lists the known ones" do
    assert {:error, msg} = Kinds.fetch("hologram")
    assert msg =~ "hologram"
    assert msg =~ "image"
  end

  test "every glimpse has valid metadata" do
    for glimpse <- Kinds.all() do
      assert Kinds.check(glimpse) == :ok, inspect(glimpse)
    end
  end

  test "glimpse names are unique" do
    names = Enum.map(Kinds.all(), & &1.name())
    assert names == Enum.uniq(names)
  end

  test "check accepts good metadata" do
    assert Kinds.check(Bad) == :ok
  end

  for {field, value, expected} <- [
        {:name, "Bad Name", "name"},
        {:name, "", "name"},
        {:name, "1bad", "name"},
        {:description, "  ", "description"},
        {:tags, [], "tags"},
        {:tags, ["Photo"], "Photo"},
        {:tags, ["photo", "photo"], "photo"},
        {:tags, ["two words"], "two words"}
      ] do
    test "check rejects #{field} #{inspect(value)}" do
      Process.put(unquote(field), unquote(Macro.escape(value)))
      assert {:error, msg} = Kinds.check(Bad)
      assert msg =~ unquote(expected)
    end
  end
end
