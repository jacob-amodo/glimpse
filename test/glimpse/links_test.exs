defmodule Glimpse.LinksTest do
  use ExUnit.Case, async: true

  alias Glimpse.Links

  doctest Links

  @moduletag :tmp_dir

  test "web pages, YouTube and video URLs", %{tmp_dir: _dir} do
    assert Links.target("https://example.org/a?b=1") ==
             {:ok, "web", %{"url" => "https://example.org/a?b=1"}, "example.org"}

    assert {:ok, "video", %{"source" => _}, "www.youtube.com"} =
             Links.target("https://www.youtube.com/watch?v=x")

    assert {:ok, "video", _, _} = Links.target("http://cdn.example.org/clip.MP4")
    assert {:error, _} = Links.target("mailto:a@b.c")
    assert {:error, _} = Links.target("lib/relative.ex")
  end

  test "files by type, with line suffixes dropped", %{tmp_dir: dir} do
    for name <- ~w(a.png b.mov c.ex), do: File.write!(Path.join(dir, name), "x")

    assert Links.target(Path.join(dir, "a.png")) ==
             {:ok, "image", %{"path" => Path.join(dir, "a.png")}, "a.png"}

    assert {:ok, "video", %{"source" => _}, "b.mov"} =
             Links.target("file://" <> Path.join(dir, "b.mov"))

    assert {:error, "no glimpse shows c.ex"} = Links.target(Path.join(dir, "c.ex:12:4"))
    assert {:error, "no glimpse shows c.ex"} = Links.target(Path.join(dir, "c.ex#L3"))
    File.write!(Path.join(dir, "d.html"), "<p>")

    assert Links.target(Path.join(dir, "d.html:4")) ==
             {:ok, "web", %{"url" => Path.join(dir, "d.html")}, "d.html"}

    assert {:error, "no such file: " <> _} = Links.target(Path.join(dir, "missing.ex"))
    assert {:error, _} = Links.target(dir)
  end
end
