defmodule Glimpse.CLITest do
  use ExUnit.Case

  alias Glimpse.{CLI, SocketServer, Windows}
  alias Glimpse.Google.Token
  alias Glimpse.Test.GoogleFake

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

    test "open keeps URLs and expands paths, in arguments and :path switches" do
      {:request, %{"params" => params}} =
        CLI.parse(["open", "web", "https://example.com/a", "--style", "h1 {}"])

      assert params == %{"url" => "https://example.com/a", "style" => "h1 {}"}

      {:request, %{"params" => params}} = CLI.parse(~w(open web page.html --css theme.css))
      assert params == %{"url" => Path.expand("page.html"), "css" => Path.expand("theme.css")}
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
      assert CLI.parse(~w(ping)) == {:request, %{"op" => "ping"}}
      assert {:error, _} = CLI.parse(~w(close))
      assert {:error, msg} = CLI.parse(~w(dance))
      assert msg =~ "dance"
    end

    test "kinds and find are answered locally, from the catalog" do
      assert {:local, entries} = CLI.parse(~w(kinds))

      assert Enum.map(entries, & &1.name) == [
               "agenda",
               "agent",
               "drawing",
               "email",
               "fake",
               "image",
               "map",
               "model",
               "transcript",
               "video",
               "vim",
               "web"
             ]

      assert {:local, [%{name: "image"}]} = CLI.parse(~w(find a photo))
      assert {:local, []} = CLI.parse(~w(find hologram))
      assert {:error, msg} = CLI.parse(~w(find))
      assert msg =~ "find"
    end

    test "help" do
      assert {:help, text} = CLI.parse([])
      assert text =~ "open image"
      assert text =~ "find WORDS"
      assert {:help, _} = CLI.parse(~w(help))
      assert {:help, _} = CLI.parse(~w(--help))
    end
  end

  describe "run/1" do
    setup do
      dir = Path.join(System.tmp_dir!(), "cd-#{System.unique_integer([:positive])}")
      path = Path.join(dir, "d.sock")
      System.put_env("GLIMPSE_SOCKET", path)

      on_exit(fn ->
        System.delete_env("GLIMPSE_SOCKET")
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

    test "kinds and find need no daemon" do
      assert {0, out} = CLI.run(~w(find photo))
      assert [%{"name" => "image", "tags" => [_ | _]}] = JSON.decode!(out)
      assert {0, out} = CLI.run(~w(kinds))
      assert length(JSON.decode!(out)) == 12
    end

    test "help needs no daemon and exits 0" do
      assert {0, text} = CLI.run([])
      assert text =~ "glimpse"
    end
  end

  describe "drive" do
    @describetag :tmp_dir

    setup %{tmp_dir: dir}, do: GoogleFake.install(dir)

    test "status when signed out and signed in" do
      assert CLI.run(["drive", "status"]) == {0, ~s({"signed_in":false})}
      GoogleFake.sign_in()
      assert {0, json} = CLI.run(["drive", "status"])
      assert JSON.decode!(json) == %{"signed_in" => true, "email" => "user@example.com"}
    end

    test "logout signs out" do
      GoogleFake.sign_in()
      assert CLI.run(["drive", "logout"]) == {0, ~s({"signed_in":false})}
      refute Token.signed_in?()
    end

    test "other subcommands are errors" do
      assert {1, json} = CLI.run(["drive", "upload"])
      assert json =~ "login, status or logout"
    end
  end

  describe "act" do
    test "parses an action's arguments and switches, by the window's kind" do
      assert CLI.parse(["act", "fake-12", "echo", "hello", "--times", "2"]) ==
               {:request,
                %{
                  "op" => "act",
                  "id" => "fake-12",
                  "action" => "echo",
                  "params" => %{"word" => "hello", "times" => 2}
                }}

      assert {:request, %{"params" => %{"fraction" => 0.5}}} =
               CLI.parse(["act", "transcript-3", "goto", "--fraction", "0.5"])
    end

    test "errors name what is wrong" do
      assert {:error, msg} = CLI.parse(["act", "fake-1", "dance"])
      assert msg =~ "known: echo"
      assert {:error, msg} = CLI.parse(["act", "image-1", "goto"])
      assert msg =~ "image windows have no actions"
      assert {:error, msg} = CLI.parse(["act", "fake-1", "echo"])
      assert msg =~ "takes 1 argument"
      assert {:error, msg} = CLI.parse(["act", "fake-1", "echo", "x", "--loud"])
      assert msg =~ "--loud"
      assert {:error, msg} = CLI.parse(["act", "nope-1", "x"])
      assert msg =~ "unknown glimpse"
      assert {:error, _msg} = CLI.parse(["act", "fake-1"])
    end
  end

  describe "inbox" do
    test "reads without waiting, or waits up to --timeout seconds (default an hour)" do
      assert CLI.parse(["inbox"]) == {:request, %{"op" => "inbox", "wait_ms" => 0}}

      assert CLI.parse(["inbox", "--wait"]) ==
               {:request, %{"op" => "inbox", "wait_ms" => 3_600_000}}

      assert CLI.parse(["inbox", "--wait", "--timeout", "5"]) ==
               {:request, %{"op" => "inbox", "wait_ms" => 5_000}}
    end

    test "rejects other arguments" do
      assert {:error, _message} = CLI.parse(["inbox", "now"])
      assert {:error, _message} = CLI.parse(["inbox", "--wait", "--timeout", "0"])
    end
  end
end
