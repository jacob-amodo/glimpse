defmodule Glimpse.EmailHelperGuiTest do
  @moduledoc """
  Drives the real Swift email helper, so it opens a real window for a
  moment. Excluded by default; run with `mix test --only gui`.
  """
  use ExUnit.Case

  @moduletag :gui

  test "opens with the header above the body, handles jumps, closes" do
    helper = Application.app_dir(:glimpse, "priv/native/bin/email-glimpse")
    assert File.exists?(helper), "build the helper first: mix compile"
    port = Port.open({:spawn_executable, helper}, [:binary, :exit_status, {:line, 65_536}])

    content = %{
      "subject" => "A subject long enough to wrap onto a second line in the header",
      "sender" => "Ana Lopez",
      "address" => "ana@example.com",
      "date" => "2026-12-10T12:11:24Z",
      "paragraphs" => for(i <- 1..30, do: "Paragraph #{i} of the test email body."),
      "lines" => 10,
      "size" => 20.0
    }

    Port.command(
      port,
      JSON.encode!(%{"window" => %{"x" => 100, "y" => 120}, "content" => content}) <> "\n"
    )

    assert_receive {^port, {:data, {:eol, line}}}, 6_000
    assert %{"event" => "ready", "frame" => frame} = JSON.decode!(line)
    # Ten body lines plus a two-line subject and the sender line.
    assert frame["height"] > 10 * 20 + 2 * 20
    assert frame["width"] > 400 and frame["width"] < 1200

    Port.command(port, ~s({"cmd":"goto","item":12,"marks":[12]}\n))
    refute_receive {^port, {:exit_status, _status}}, 300

    Port.command(port, ~s({"cmd":"close"}\n))
    assert_receive {^port, {:data, {:eol, closed}}}, 2_000
    assert JSON.decode!(closed) == %{"event" => "closed", "by" => "command"}
    assert_receive {^port, {:exit_status, 0}}, 2_000
  end
end
