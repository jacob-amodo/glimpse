defmodule Glimpse.CatalogTest do
  use ExUnit.Case, async: true

  alias Glimpse.Catalog

  defp names({:ok, entries}), do: Enum.map(entries, & &1.name)

  test "entries describe every glimpse" do
    image = Enum.find(Catalog.entries(), &(&1.name == "image"))

    assert %{
             name: "image",
             description: description,
             tags: tags,
             args: ["path"],
             options: [],
             usage: "glimpse open image PATH [window options]"
           } = image

    assert description =~ "image"
    assert "photo" in tags
  end

  test "entries list each glimpse's own switches as options" do
    fake = Enum.find(Catalog.entries(), &(&1.name == "fake"))
    assert fake.options == ["--delay"]
    assert fake.usage == "glimpse open fake MODE [--delay DELAY] [window options]"
  end

  test "find matches tags, case-insensitively and allowing plurals" do
    assert names(Catalog.find("photo")) == ["image"]
    assert names(Catalog.find("PNG")) == ["image"]
    assert names(Catalog.find("screenshots")) == ["image"]
  end

  test "web pages with custom CSS find the web glimpse" do
    assert {:ok, [%{name: "web", usage: usage} | _]} = Catalog.find("styled website")
    assert usage == "glimpse open web URL [--css CSS] [--style STYLE] [window options]"
    assert names(Catalog.find("html css")) == ["web"]
  end

  test "videos, streams and YouTube find the video glimpse" do
    for query <- ["youtube", "rtsp camera", "play a movie clip"] do
      assert {:ok, [%{name: "video"} | _]} = Catalog.find(query), query
    end

    assert {:ok,
            [
              %{
                usage:
                  "glimpse open video SOURCE [--audio AUDIO] [--volume VOLUME] [--loop] [--max-height MAX_HEIGHT] [window options]"
              }
              | _
            ]} =
             Catalog.find("video")
  end

  test "find matches words in the description" do
    assert names(Catalog.find("aspect ratio")) == ["image"]
  end

  test "find ignores words that match nothing" do
    assert names(Catalog.find("show the user a photo")) == ["image"]
  end

  test "find ranks a name match over a tag match" do
    # "image" is image's name; "test" is one of fake's tags.
    assert names(Catalog.find("test image")) == ["image", "fake"]
  end

  test "find with only short and filler words is an error" do
    assert {:error, _} = Catalog.find("a to show the user")
  end

  test "find returns an empty list when nothing matches" do
    assert Catalog.find("hologram") == {:ok, []}
  end

  test "find needs at least one word" do
    assert {:error, msg} = Catalog.find("")
    assert msg =~ "find"
    assert {:error, _} = Catalog.find("  -- ")
  end

  test "entries list each glimpse's actions" do
    entries = Map.new(Catalog.entries(), &{&1.name, &1})

    assert entries["transcript"].actions == [
             "glimpse act ID goto [--utterance UTTERANCE] [--fraction FRACTION]",
             "glimpse act ID find TEXT [--match MATCH]",
             "glimpse act ID unmark"
           ]

    assert entries["fake"].actions == ["glimpse act ID echo WORD [--times TIMES]"]
    assert entries["image"].actions == []
  end
end
