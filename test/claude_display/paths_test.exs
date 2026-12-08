defmodule ClaudeDisplay.PathsTest do
  # Not async: changes environment variables and application env.
  use ExUnit.Case

  alias ClaudeDisplay.Paths

  test "socket prefers the environment variable" do
    System.put_env("CLAUDE_DISPLAY_SOCKET", "/tmp/x.sock")
    on_exit(fn -> System.delete_env("CLAUDE_DISPLAY_SOCKET") end)
    assert Paths.socket() == "/tmp/x.sock"
  end

  test "socket defaults to the user's home" do
    System.delete_env("CLAUDE_DISPLAY_SOCKET")
    assert Paths.socket() == Path.expand("~/.claude-display/daemon.sock")
  end

  test "helper uses the configured helper_dir" do
    dir = Application.fetch_env!(:claude_display, :helper_dir)
    assert Paths.helper("fake-glimpse") == Path.join(dir, "fake-glimpse")
  end

  test "helper defaults to priv/native/bin" do
    dir = Application.fetch_env!(:claude_display, :helper_dir)
    Application.delete_env(:claude_display, :helper_dir)
    on_exit(fn -> Application.put_env(:claude_display, :helper_dir, dir) end)

    assert Paths.helper("image-glimpse") ==
             Application.app_dir(:claude_display, "priv/native/bin/image-glimpse")
  end
end
