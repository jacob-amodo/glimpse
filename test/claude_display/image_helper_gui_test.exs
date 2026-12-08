defmodule ClaudeDisplay.ImageHelperGuiTest do
  @moduledoc """
  Drives the real Swift image helper, so it opens a real window for a moment.
  Excluded by default; run with `mix test --only gui`.
  """
  use ExUnit.Case

  @moduletag :gui
  @moduletag :tmp_dir

  # A 2x1 px PNG (red, blue), built by hand so the test needs no fixtures.
  defp png_2x1 do
    chunk = fn type, data ->
      <<byte_size(data)::32, type::binary, data::binary, :erlang.crc32(type <> data)::32>>
    end

    header = <<2::32, 1::32, 8, 2, 0, 0, 0>>
    pixels = :zlib.compress(<<0, 255, 0, 0, 0, 0, 255>>)

    <<137, "PNG", 13, 10, 26, 10>> <>
      chunk.("IHDR", header) <> chunk.("IDAT", pixels) <> chunk.("IEND", "")
  end

  defp run_helper(config) do
    helper = Application.app_dir(:claude_display, "priv/native/bin/image-display")
    assert File.exists?(helper), "build the helper first: mix compile"

    port =
      Port.open({:spawn_executable, helper}, [:binary, :exit_status, {:line, 65_536}])

    Port.command(port, JSON.encode!(config) <> "\n")
    port
  end

  defp next_event(port) do
    assert_receive {^port, {:data, {:eol, line}}}, 5_000
    JSON.decode!(line)
  end

  test "shows an image at the requested place, then closes on command", %{tmp_dir: dir} do
    path = Path.join(dir, "rb.png")
    File.write!(path, png_2x1())

    port =
      run_helper(%{
        "window" => %{"x" => 100, "y" => 120, "width" => 200},
        "content" => %{"path" => path}
      })

    assert %{"event" => "ready", "frame" => frame} = next_event(port)
    assert frame == %{"x" => 100, "y" => 120, "width" => 200, "height" => 100}

    Port.command(port, ~s({"cmd":"close"}\n))
    assert next_event(port) == %{"event" => "closed", "by" => "command"}
    assert_receive {^port, {:exit_status, 0}}, 2_000
  end

  test "reports an unreadable image", %{tmp_dir: dir} do
    path = Path.join(dir, "bad.png")
    File.write!(path, "nope")

    port = run_helper(%{"window" => %{}, "content" => %{"path" => path}})
    assert %{"event" => "error", "message" => msg} = next_event(port)
    assert msg =~ "bad.png"
    assert_receive {^port, {:exit_status, 1}}, 2_000
  end
end
