defmodule ClaudeDisplay.CLITest do
  use ExUnit.Case

  alias ClaudeDisplay.{CLI, SocketServer, Windows}

  describe "parse/1" do
    test "open with positional args and window switches" do
      assert CLI.parse(~w(open fake ok --x 5 --width 300.5 --on-top --title hi)) ==
               {:request,
                %{
                  "op" => "open",
                  "kind" => "fake",
                  "params" => %{
                    "mode" => "ok",
                    "x" => 5.0,
                    "width" => 300.5,
                    "on_top" => true,
                    "title" => "hi"
                  }
                }}
    end

    test "open expands :path arguments against the working directory" do
      {:request, %{"params" => %{"path" => path}}} = CLI.parse(~w(open image pic.png))
      assert path == Path.expand("pic.png")
    end

    test "open accepts the kind's own switches" do
      {:request, %{"params" => params}} = CLI.parse(~w(open fake ok --delay 1))
      assert params == %{"mode" => "ok", "delay" => 1.0}
    end

    test "open errors" do
      assert {:error, msg} = CLI.parse(~w(open hologram x))
      assert msg =~ "hologram"
      assert {:error, msg} = CLI.parse(~w(open image))
      assert msg =~ "path"
      assert {:error, _} = CLI.parse(~w(open image a.png b.png))
      assert {:error, msg} = CLI.parse(~w(open image a.png --zoom 2))
      assert msg =~ "zoom"
      assert {:error, _} = CLI.parse(~w(open))
    end

    test "other commands" do
      assert CLI.parse(~w(list)) == {:request, %{"op" => "list"}}
      assert CLI.parse(~w(close image-3)) == {:request, %{"op" => "close", "id" => "image-3"}}
      assert CLI.parse(~w(close --all)) == {:request, %{"op" => "close_all"}}
      assert CLI.parse(~w(kinds)) == {:request, %{"op" => "kinds"}}
      assert CLI.parse(~w(ping)) == {:request, %{"op" => "ping"}}
      assert {:error, _} = CLI.parse(~w(close))
      assert {:error, msg} = CLI.parse(~w(dance))
      assert msg =~ "dance"
    end

    test "help" do
      assert {:help, text} = CLI.parse([])
      assert text =~ "open image"
      assert {:help, _} = CLI.parse(~w(help))
      assert {:help, _} = CLI.parse(~w(--help))
    end
  end

  describe "run/1" do
    setup do
      dir = Path.join(System.tmp_dir!(), "cd-#{System.unique_integer([:positive])}")
      path = Path.join(dir, "d.sock")
      System.put_env("CLAUDE_DISPLAY_SOCKET", path)

      on_exit(fn ->
        System.delete_env("CLAUDE_DISPLAY_SOCKET")
        Windows.close_all()
        File.rm_rf!(dir)
      end)

      %{path: path}
    end

    test "prints the result as JSON", %{path: path} do
      start_supervised!({SocketServer, path})
      assert {0, out} = CLI.run(~w(open fake ok))
      assert %{"id" => "fake-" <> _} = JSON.decode!(out)
      assert {0, out} = CLI.run(~w(list))
      assert [_] = JSON.decode!(out)
    end

    test "prints errors as JSON with status 1", %{path: path} do
      start_supervised!({SocketServer, path})
      assert {1, out} = CLI.run(~w(close nope))
      assert %{"error" => _} = JSON.decode!(out)
      assert {1, out} = CLI.run(~w(dance))
      assert %{"error" => _} = JSON.decode!(out)
    end

    test "reports a missing daemon" do
      assert {1, out} = CLI.run(~w(ping))
      assert JSON.decode!(out)["error"] =~ "not running"
    end

    test "help needs no daemon and exits 0" do
      assert {0, text} = CLI.run([])
      assert text =~ "claude-display"
    end
  end
end
