defmodule ClaudeDisplay.ProtocolTest do
  use ExUnit.Case

  alias ClaudeDisplay.{Protocol, Windows}

  setup do
    Windows.close_all()
    on_exit(fn -> Windows.close_all() end)
  end

  defp call(request) do
    line = Protocol.handle_line(JSON.encode!(request) <> "\n")
    assert String.ends_with?(line, "\n")
    JSON.decode!(line)
  end

  test "ping" do
    assert call(%{"op" => "ping"}) == %{"ok" => true, "result" => %{"pong" => true}}
  end

  test "kinds lists each kind with its arguments" do
    %{"ok" => true, "result" => kinds} = call(%{"op" => "kinds"})
    assert %{"kind" => "image", "args" => ["path"]} in kinds
  end

  test "open, list, close, close_all" do
    %{"ok" => true, "result" => %{"id" => id}} =
      call(%{"op" => "open", "kind" => "fake", "params" => %{"mode" => "ok"}})

    assert %{"ok" => true, "result" => [%{"id" => ^id, "kind" => "fake"}]} =
             call(%{"op" => "list"})

    assert call(%{"op" => "close", "id" => id}) == %{"ok" => true, "result" => %{"closed" => id}}

    call(%{"op" => "open", "kind" => "fake", "params" => %{"mode" => "ok"}})
    assert call(%{"op" => "close_all"}) == %{"ok" => true, "result" => %{"closed" => 1}}
  end

  test "open without params uses none" do
    assert %{"ok" => false, "error" => msg} = call(%{"op" => "open", "kind" => "fake"})
    assert msg =~ "mode"
  end

  test "errors are reported, not raised" do
    assert %{"ok" => false, "error" => _} = call(%{"op" => "close", "id" => "nope"})
    assert %{"ok" => false, "error" => msg} = call(%{"op" => "fly"})
    assert msg =~ "fly"
    assert %{"ok" => false, "error" => _} = call(%{"op" => "open", "kind" => 5})
    assert %{"ok" => false, "error" => _} = call(["not", "an", "object"])

    assert %{"ok" => false, "error" => msg} = JSON.decode!(Protocol.handle_line("{nope\n"))
    assert msg =~ "JSON"
  end
end
