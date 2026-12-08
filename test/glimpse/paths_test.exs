defmodule Glimpse.PathsTest do
  # Not async: changes environment variables and application env.
  use ExUnit.Case

  alias Glimpse.Paths

  test "socket prefers the environment variable" do
    System.put_env("GLIMPSE_SOCKET", "/tmp/x.sock")
    on_exit(fn -> System.delete_env("GLIMPSE_SOCKET") end)
    assert Paths.socket() == "/tmp/x.sock"
  end

  test "socket defaults to the user's home" do
    System.delete_env("GLIMPSE_SOCKET")
    assert Paths.socket() == Path.expand("~/.glimpse/daemon.sock")
  end

  test "helper uses the configured helper_dir" do
    dir = Application.fetch_env!(:glimpse, :helper_dir)
    assert Paths.helper("fake-glimpse") == Path.join(dir, "fake-glimpse")
  end

  test "helper defaults to priv/native/bin" do
    dir = Application.fetch_env!(:glimpse, :helper_dir)
    Application.delete_env(:glimpse, :helper_dir)
    on_exit(fn -> Application.put_env(:glimpse, :helper_dir, dir) end)

    assert Paths.helper("image-glimpse") ==
             Application.app_dir(:glimpse, "priv/native/bin/image-glimpse")
  end

  test "executable uses the configured path when it is executable" do
    Application.put_env(:glimpse, :executables, %{"ffmpeg" => "/bin/sh"})
    on_exit(fn -> Application.delete_env(:glimpse, :executables) end)
    assert Paths.executable("ffmpeg") == "/bin/sh"
  end

  test "executable is nil when the configured path is not executable" do
    Application.put_env(:glimpse, :executables, %{"ffmpeg" => "/nonexistent/ffmpeg"})
    on_exit(fn -> Application.delete_env(:glimpse, :executables) end)
    assert Paths.executable("ffmpeg") == nil
  end

  test "executable searches PATH" do
    assert Paths.executable("sh") == System.find_executable("sh")
    assert Paths.executable("no-such-tool-glimpse") == nil
  end
end
