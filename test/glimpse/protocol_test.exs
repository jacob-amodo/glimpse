defmodule Glimpse.ProtocolTest do
  use ExUnit.Case

  alias Glimpse.{Protocol, Windows}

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

  test "act" do
    %{"result" => %{"id" => id}} =
      call(%{"op" => "open", "kind" => "fake", "params" => %{"mode" => "ok"}})

    assert call(%{"op" => "act", "id" => id, "action" => "echo", "params" => %{"word" => "x"}}) ==
             %{"ok" => true, "result" => %{"echoed" => "x", "times" => 1, "mode" => "ok"}}

    assert %{"ok" => false, "error" => "act: missing" <> _} = call(%{"op" => "act", "id" => id})
  end

  test "inbox: what a window sent, kept until acknowledged" do
    Glimpse.Inbox.ack(Enum.map(Glimpse.Inbox.pending(0), & &1["id"]))

    assert %{"ok" => true, "result" => %{"id" => id}} =
             call(%{
               "op" => "open",
               "kind" => "fake",
               "params" => %{"mode" => "send", "title" => "Mail"}
             })

    Process.sleep(200)

    assert %{"ok" => true, "result" => [selection, message]} =
             call(%{"op" => "inbox", "wait_ms" => 2_000})

    assert %{
             "type" => "selection",
             "window" => ^id,
             "kind" => "fake",
             "title" => "Mail",
             "text" => "Selected lines",
             "items" => [1, 3]
           } = selection

    refute Map.has_key?(selection, "selection")

    assert %{
             "type" => "message",
             "text" => "What does this mean?",
             "selection" => "Selected lines",
             "items" => [1]
           } = message

    ids = [selection["id"], message["id"]]

    assert call(%{"op" => "inbox_ack", "ids" => ids}) == %{
             "ok" => true,
             "result" => %{"acked" => 2}
           }

    assert call(%{"op" => "inbox"}) == %{"ok" => true, "result" => []}
    assert %{"ok" => false} = call(%{"op" => "inbox", "wait_ms" => -1})
    assert %{"ok" => false} = call(%{"op" => "inbox_ack", "ids" => ["x"]})
  end
end
