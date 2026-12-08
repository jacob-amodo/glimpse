defmodule Glimpse.KindsTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds

  test "fetches a known kind" do
    assert Kinds.fetch("image") == {:ok, Glimpse.Kinds.Image}
  end

  test "unknown kind lists the known ones" do
    assert {:error, msg} = Kinds.fetch("hologram")
    assert msg =~ "hologram"
    assert msg =~ "image"
  end
end
