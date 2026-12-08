defmodule ClaudeDisplay.WindowsTest do
  # Not async: windows share the application's registry and supervisor.
  use ExUnit.Case

  alias ClaudeDisplay.Windows

  setup do
    Windows.close_all()
    on_exit(fn -> Windows.close_all() end)
  end

  test "open reports the window and list shows it" do
    assert {:ok, info} = Windows.open("fake", %{"mode" => "ok", "title" => "hello"})
    assert info.kind == "fake"
    assert info.title == "hello"
    assert info.id =~ ~r/^fake-\d+$/
    assert info.frame == %{"x" => 10, "y" => 20, "width" => 300, "height" => 200}
    assert {:ok, _, _} = DateTime.from_iso8601(info.opened_at)
    assert Windows.list() == [info]
  end

  test "ids are unique and list is oldest first" do
    {:ok, a} = Windows.open("fake", %{"mode" => "ok"})
    {:ok, b} = Windows.open("fake", %{"mode" => "ok"})
    assert a.id != b.id
    assert Enum.map(Windows.list(), & &1.id) == [a.id, b.id]
  end

  test "close removes the window" do
    {:ok, info} = Windows.open("fake", %{"mode" => "ok"})
    assert Windows.close(info.id) == :ok
    assert Windows.list() == []
  end

  test "close of an unknown id is an error" do
    assert {:error, msg} = Windows.close("fake-0")
    assert msg =~ "fake-0"
  end

  test "close_all counts the windows it closed" do
    {:ok, _} = Windows.open("fake", %{"mode" => "ok"})
    {:ok, _} = Windows.open("fake", %{"mode" => "ok"})
    assert Windows.close_all() == 2
    assert Windows.list() == []
  end

  test "a window the user closes disappears from the list" do
    {:ok, _} = Windows.open("fake", %{"mode" => "user_close"})
    Process.sleep(500)
    assert Windows.list() == []
  end

  test "helper errors are reported" do
    assert Windows.open("fake", %{"mode" => "error"}) == {:error, "fake failure"}
    assert {:error, msg} = Windows.open("fake", %{"mode" => "crash"})
    assert msg =~ "3"
    assert {:error, msg} = Windows.open("fake", %{"mode" => "hang"})
    assert msg =~ "ready"
    assert Windows.list() == []
  end

  test "validation errors stop the window opening" do
    assert {:error, msg} = Windows.open("fake", %{"mode" => "nonsense"})
    assert msg =~ "mode"
    assert {:error, msg} = Windows.open("fake", %{"mode" => "ok", "width" => -5})
    assert msg =~ "width"
    assert {:error, msg} = Windows.open("hologram", %{})
    assert msg =~ "hologram"
  end

  test "closing a window whose helper ignores close kills it" do
    {:ok, info} = Windows.open("fake", %{"mode" => "ok"})
    [{pid, _}] = Registry.lookup(ClaudeDisplay.WindowRegistry, info.id)
    ref = Process.monitor(pid)
    assert Windows.close(info.id) == :ok
    assert_receive {:DOWN, ^ref, :process, ^pid, _}, 1_000
  end
end
