defmodule ClaudeDisplay.Displays.ImageTest do
  use ExUnit.Case, async: true

  alias ClaudeDisplay.Displays.Image

  @moduletag :tmp_dir

  test "accepts an existing image file", %{tmp_dir: dir} do
    path = Path.join(dir, "a.PNG")
    File.write!(path, "not really a png; the helper checks content")
    assert Image.validate(%{"path" => path}) == {:ok, %{"path" => path}}
  end

  test "requires path" do
    assert {:error, msg} = Image.validate(%{})
    assert msg =~ "path"
  end

  test "rejects a relative path" do
    assert {:error, msg} = Image.validate(%{"path" => "a.png"})
    assert msg =~ "absolute"
  end

  test "rejects a missing file", %{tmp_dir: dir} do
    assert {:error, msg} = Image.validate(%{"path" => Path.join(dir, "nope.png")})
    assert msg =~ "nope.png"
  end

  test "rejects a directory", %{tmp_dir: dir} do
    sub = Path.join(dir, "d.png")
    File.mkdir_p!(sub)
    assert {:error, _} = Image.validate(%{"path" => sub})
  end

  test "rejects an unsupported extension", %{tmp_dir: dir} do
    path = Path.join(dir, "notes.txt")
    File.write!(path, "")
    assert {:error, msg} = Image.validate(%{"path" => path})
    assert msg =~ ".txt"
  end

  test "rejects unknown keys", %{tmp_dir: dir} do
    path = Path.join(dir, "a.jpg")
    File.write!(path, "")
    assert {:error, msg} = Image.validate(%{"path" => path, "zoom" => 2})
    assert msg =~ "zoom"
  end
end
