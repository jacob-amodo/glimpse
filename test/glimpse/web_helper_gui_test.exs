defmodule Glimpse.WebHelperGuiTest do
  @moduledoc """
  Drives the real Swift web helper, so it opens a real window for a moment.
  Excluded by default; run with `mix test --only gui`.
  """
  use ExUnit.Case

  @moduletag :gui
  @moduletag :tmp_dir

  defp run_helper(config) do
    helper = Application.app_dir(:glimpse, "priv/native/bin/web-glimpse")
    assert File.exists?(helper), "build the helper first: mix compile"

    port =
      Port.open({:spawn_executable, helper}, [:binary, :exit_status, {:line, 65_536}])

    Port.command(port, JSON.encode!(config) <> "\n")
    port
  end

  defp next_event(port) do
    assert_receive {^port, {:data, {:eol, line}}}, 6_000
    JSON.decode!(line)
  end

  test "shows a local page with custom CSS, then closes on command", %{tmp_dir: dir} do
    path = Path.join(dir, "page.html")
    File.write!(path, "<h1>Hello</h1>")

    port =
      run_helper(%{
        "window" => %{"x" => 100, "y" => 120, "width" => 300, "height" => 200},
        "content" => %{"file" => path, "css" => "h1 { color: rebeccapurple; }"}
      })

    assert %{"event" => "ready", "frame" => frame} = next_event(port)
    assert frame == %{"x" => 100, "y" => 120, "width" => 300, "height" => 200}

    Port.command(port, ~s({"cmd":"close"}\n))
    assert next_event(port) == %{"event" => "closed", "by" => "command"}
    assert_receive {^port, {:exit_status, 0}}, 2_000
  end

  test "reports a page that cannot load" do
    # Port 9 (discard) is closed on a normal Mac, so the connection is refused.
    port =
      run_helper(%{"window" => %{}, "content" => %{"url" => "http://127.0.0.1:9/", "css" => ""}})

    assert %{"event" => "error", "message" => message} = next_event(port)
    assert message =~ "cannot load"
    assert_receive {^port, {:exit_status, 1}}, 2_000
  end
end
