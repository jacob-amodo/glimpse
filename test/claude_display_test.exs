defmodule ClaudeDisplayTest do
  use ExUnit.Case
  doctest ClaudeDisplay

  test "greets the world" do
    assert ClaudeDisplay.hello() == :world
  end
end
