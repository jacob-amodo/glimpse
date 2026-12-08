defmodule ClaudeDisplay.SocketServerTest do
  use ExUnit.Case

  alias ClaudeDisplay.{Client, SocketServer, Windows}

  setup do
    dir = Path.join(System.tmp_dir!(), "cd-#{System.unique_integer([:positive])}")
    path = Path.join(dir, "d.sock")
    on_exit(fn -> File.rm_rf!(dir) end)
    on_exit(fn -> Windows.close_all() end)
    %{path: path, dir: dir}
  end

  test "answers requests over the socket", %{path: path, dir: dir} do
    start_supervised!({SocketServer, path})
    assert File.stat!(dir).access == :read_write
    assert Bitwise.band(File.stat!(dir).mode, 0o777) == 0o700

    assert Client.request(%{"op" => "ping"}, path) == {:ok, %{"pong" => true}}

    assert {:ok, %{"id" => id}} =
             Client.request(
               %{"op" => "open", "kind" => "fake", "params" => %{"mode" => "ok"}},
               path
             )

    assert {:ok, [%{"id" => ^id}]} = Client.request(%{"op" => "list"}, path)
    assert {:error, _} = Client.request(%{"op" => "close", "id" => "nope"}, path)
  end

  test "one connection can send several requests", %{path: path} do
    start_supervised!({SocketServer, path})
    {:ok, sock} = :gen_tcp.connect({:local, path}, 0, [:binary, packet: :line, active: false])

    for _ <- 1..3 do
      :ok = :gen_tcp.send(sock, ~s({"op":"ping"}\n))
      assert {:ok, line} = :gen_tcp.recv(sock, 0, 1_000)
      assert JSON.decode!(line)["ok"]
    end
  end

  test "refuses to start when a daemon already answers", %{path: path} do
    start_supervised!({SocketServer, path})
    Process.flag(:trap_exit, true)
    assert {:error, _} = SocketServer.start_link(path)
  end

  test "replaces a stale socket file", %{path: path, dir: dir} do
    File.mkdir_p!(dir)
    File.write!(path, "")
    start_supervised!({SocketServer, path})
    assert Client.request(%{"op" => "ping"}, path) == {:ok, %{"pong" => true}}
  end

  test "client explains a missing daemon", %{path: path} do
    assert {:error, msg} = Client.request(%{"op" => "ping"}, path)
    assert msg =~ "not running"
  end
end
