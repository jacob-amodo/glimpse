defmodule ClaudeDisplay.DisplaysTest do
  use ExUnit.Case, async: true

  alias ClaudeDisplay.Displays

  test "fetches a known kind" do
    assert Displays.fetch("image") == {:ok, ClaudeDisplay.Displays.Image}
  end

  test "unknown kind lists the known ones" do
    assert {:error, msg} = Displays.fetch("hologram")
    assert msg =~ "hologram"
    assert msg =~ "image"
  end
end
