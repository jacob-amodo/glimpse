defmodule Glimpse.TranscriptHelperGuiTest do
  @moduledoc """
  Drives the real Swift transcript helper, so it opens a real window for a
  moment. Excluded by default; run with `mix test --only gui`.
  """
  use ExUnit.Case

  @moduletag :gui

  defp run_helper(config) do
    helper = Application.app_dir(:glimpse, "priv/native/bin/transcript-glimpse")
    assert File.exists?(helper), "build the helper first: mix compile"
    port = Port.open({:spawn_executable, helper}, [:binary, :exit_status, {:line, 65_536}])
    Port.command(port, JSON.encode!(config) <> "\n")
    port
  end

  defp next_event(port) do
    assert_receive {^port, {:data, {:eol, line}}}, 6_000
    JSON.decode!(line)
  end

  defp utterances(n),
    do: for(i <- 1..n, do: %{"speaker" => nil, "text" => "Line number #{i} of the test"})

  test "opens at its natural size: lines tall, about ten words wide" do
    port =
      run_helper(%{
        "window" => %{"x" => 100, "y" => 120},
        "content" => %{"utterances" => utterances(40), "lines" => 12, "size" => 20.0}
      })

    assert %{"event" => "ready", "frame" => frame} = next_event(port)
    assert frame["width"] > 400 and frame["width"] < 1200
    assert frame["height"] > 12 * 20 and frame["height"] < 12 * 40

    # Jump and mark commands are handled without an answer; the helper stays up.
    Port.command(port, ~s({"cmd":"goto","item":20,"marks":[20,30]}\n))
    Port.command(port, ~s({"cmd":"mark","items":[]}\n))

    Port.command(
      port,
      ~s({"cmd":"append","utterances":[{"speaker":"Claude","text":"New line"},{"text":"Bash"}]}\n)
    )

    refute_receive {^port, {:exit_status, _status}}, 300

    Port.command(port, ~s({"cmd":"close"}\n))
    assert next_event(port) == %{"event" => "closed", "by" => "command"}
    assert_receive {^port, {:exit_status, 0}}, 2_000
  end
end
