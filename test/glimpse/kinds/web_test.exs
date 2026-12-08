defmodule Glimpse.Kinds.WebTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Web

  @moduletag :tmp_dir

  defp write(dir, name, contents) do
    path = Path.join(dir, name)
    File.write!(path, contents)
    path
  end

  describe "url" do
    test "accepts http and https URLs" do
      for url <- ["https://example.com/a?b=1", "http://localhost:4000/"] do
        assert Web.validate(%{"url" => url}) == {:ok, %{"url" => url, "css" => ""}}
      end
    end

    test "accepts an existing local file as a path or file URL", %{tmp_dir: dir} do
      path = write(dir, "my page.html", "<h1>hi</h1>")
      assert Web.validate(%{"url" => path}) == {:ok, %{"file" => path, "css" => ""}}

      file_url = "file://" <> URI.encode(path)
      assert Web.validate(%{"url" => file_url}) == {:ok, %{"file" => path, "css" => ""}}
    end

    test "is required" do
      assert {:error, msg} = Web.validate(%{})
      assert msg =~ "url"
    end

    test "rejects other schemes and URLs without a host" do
      for url <- ["ftp://example.com", "javascript:alert(1)", "https://", "localhost:3000"] do
        assert {:error, msg} = Web.validate(%{"url" => url}), url
        assert msg =~ "url"
      end
    end

    test "rejects relative, missing and directory paths", %{tmp_dir: dir} do
      assert {:error, msg} = Web.validate(%{"url" => "page.html"})
      assert msg =~ "page.html"
      assert {:error, msg} = Web.validate(%{"url" => Path.join(dir, "nope.html")})
      assert msg =~ "nope.html"
      assert {:error, _} = Web.validate(%{"url" => dir})
    end
  end

  describe "custom CSS" do
    test "reads a CSS file", %{tmp_dir: dir} do
      css = write(dir, "theme.css", "body { color: red; }")

      assert Web.validate(%{"url" => "https://example.com", "css" => css}) ==
               {:ok, %{"url" => "https://example.com", "css" => "body { color: red; }"}}
    end

    test "takes inline style text" do
      assert Web.validate(%{"url" => "https://example.com", "style" => "h1 { margin: 0 }"}) ==
               {:ok, %{"url" => "https://example.com", "css" => "h1 { margin: 0 }"}}
    end

    test "puts inline style after the file, so it wins ties", %{tmp_dir: dir} do
      css = write(dir, "theme.css", "a {}")

      assert {:ok, %{"css" => "a {}\nb {}"}} =
               Web.validate(%{"url" => "https://example.com", "css" => css, "style" => "b {}"})
    end

    test "rejects a relative, missing or non-UTF-8 CSS file", %{tmp_dir: dir} do
      bad = write(dir, "bad.css", <<0xFF, 0xFE>>)

      for {css, expected} <- [
            {"theme.css", "absolute"},
            {Path.join(dir, "nope.css"), "nope.css"},
            {bad, "UTF-8"}
          ] do
        assert {:error, msg} = Web.validate(%{"url" => "https://example.com", "css" => css})
        assert msg =~ expected
      end
    end

    test "rejects non-string style" do
      assert {:error, msg} = Web.validate(%{"url" => "https://example.com", "style" => 3})
      assert msg =~ "style"
    end
  end

  test "rejects unknown keys" do
    assert {:error, msg} = Web.validate(%{"url" => "https://example.com", "zoom" => 2})
    assert msg =~ "zoom"
  end
end
