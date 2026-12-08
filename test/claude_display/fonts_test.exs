defmodule ClaudeDisplay.FontsTest do
  use ExUnit.Case, async: true

  # Helpers load the title font from priv/fonts (see native/Shared/GlimpseFonts.swift).
  test "the title font ships in priv/fonts" do
    path = Application.app_dir(:claude_display, "priv/fonts/DraftExtended-Regular.otf")
    assert <<"OTTO", _rest::binary>> = File.read!(path)
  end
end
