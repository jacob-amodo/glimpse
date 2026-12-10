defmodule Glimpse.InboxTest do
  use ExUnit.Case, async: true

  alias Glimpse.Inbox

  setup do
    {:ok, inbox: start_supervised!({Inbox, name: nil})}
  end

  test "post adds an id and a time; pending returns entries oldest first", %{inbox: inbox} do
    assert %{"id" => 1, "text" => "a", "sent_at" => sent_at} = Inbox.post(%{"text" => "a"}, inbox)
    assert {:ok, _time, 0} = DateTime.from_iso8601(sent_at)
    Inbox.post(%{"text" => "b"}, inbox)
    assert [%{"id" => 1}, %{"id" => 2}] = Inbox.pending(0, inbox)
  end

  test "entries stay until acknowledged", %{inbox: inbox} do
    Inbox.post(%{"text" => "a"}, inbox)
    Inbox.post(%{"text" => "b"}, inbox)
    assert length(Inbox.pending(0, inbox)) == 2
    assert Inbox.ack([1, 99], inbox) == :ok
    assert [%{"id" => 2}] = Inbox.pending(0, inbox)
  end

  test "pending waits for the first entry", %{inbox: inbox} do
    reader = Task.async(fn -> Inbox.pending(5_000, inbox) end)
    Process.sleep(50)
    Inbox.post(%{"text" => "late"}, inbox)
    assert [%{"text" => "late"}] = Task.await(reader)
  end

  test "every waiting reader gets the entry", %{inbox: inbox} do
    readers = for _i <- 1..2, do: Task.async(fn -> Inbox.pending(5_000, inbox) end)
    Process.sleep(50)
    Inbox.post(%{"text" => "x"}, inbox)
    assert [[%{"text" => "x"}], [%{"text" => "x"}]] = Enum.map(readers, &Task.await/1)
  end

  test "pending gives up after wait_ms with nothing", %{inbox: inbox} do
    assert Inbox.pending(30, inbox) == []
    # A later post doesn't go to the timed-out reader, and is kept.
    Inbox.post(%{"text" => "y"}, inbox)
    assert [%{"text" => "y"}] = Inbox.pending(0, inbox)
  end
end
