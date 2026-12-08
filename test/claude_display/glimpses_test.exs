defmodule ClaudeDisplay.GlimpsesTest do
  use ExUnit.Case, async: true

  alias ClaudeDisplay.Glimpses

  test "fetches a known kind" do
    assert Glimpses.fetch("image") == {:ok, ClaudeDisplay.Glimpses.Image}
  end

  test "unknown kind lists the known ones" do
    assert {:error, msg} = Glimpses.fetch("hologram")
    assert msg =~ "hologram"
    assert msg =~ "image"
  end
end
