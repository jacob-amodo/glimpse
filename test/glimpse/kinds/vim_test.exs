defmodule Glimpse.Kinds.VimTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Vim

  doctest Vim

  @moduletag :tmp_dir

  setup do
    Application.put_env(:glimpse, :executables, %{"nvim" => "/bin/sh"})
    on_exit(fn -> Application.delete_env(:glimpse, :executables) end)
  end

  test "metadata" do
    assert Vim.name() == "vim"
    assert Vim.helper() == "vim-glimpse"
    assert :ok = Glimpse.Kinds.check(Vim)
  end

  test "validate: an existing file, defaults", %{tmp_dir: dir} do
    file = Path.join(dir, "a.txt")
    File.write!(file, "hi\n")

    assert {:ok, content} = Vim.validate(%{"file" => file})
    assert %{"nvim" => "/bin/sh", "file" => ^file, "line" => nil, "font_size" => 13} = content
    assert content["socket"] =~ ~r/glimpse-nvim-\d+\.sock$/
    assert byte_size(content["socket"]) < 100
  end

  test "validate: a new file in an existing folder, line and size", %{tmp_dir: dir} do
    file = Path.join(dir, "new.md")

    assert {:ok, %{"line" => 3, "font_size" => 15}} =
             Vim.validate(%{"file" => file, "line" => 3, "font_size" => 15})
  end

  test "validate: errors", %{tmp_dir: dir} do
    assert {:error, "vim: file is required" <> _} = Vim.validate(%{})
    assert {:error, "vim: file must be an absolute path" <> _} = Vim.validate(%{"file" => "a"})
    assert {:error, "vim: no such folder" <> _} = Vim.validate(%{"file" => "/nope/x/a.txt"})

    assert {:error, "vim: line must" <> _} =
             Vim.validate(%{"file" => Path.join(dir, "a"), "line" => 0})

    assert {:error, "vim: font_size must" <> _} =
             Vim.validate(%{"file" => Path.join(dir, "a"), "font_size" => 60})

    assert {:error, "vim: unknown parameters \"x\""} =
             Vim.validate(%{"file" => Path.join(dir, "a"), "x" => 1})
  end

  test "validate: no nvim", %{tmp_dir: dir} do
    Application.put_env(:glimpse, :executables, %{"nvim" => Path.join(dir, "missing")})
    assert {:error, "vim: needs Neovim" <> _} = Vim.validate(%{"file" => Path.join(dir, "a")})
  end

  @content %{"socket" => "/tmp/s.sock"}

  test "keys and cmd" do
    assert Vim.act("keys", %{"keys" => "ihello<Esc>"}, @content) ==
             {:ok, %{"cmd" => "keys", "keys" => "ihello<Esc>"},
              %{"sent" => "ihello<Esc>", "socket" => "/tmp/s.sock"}}

    assert Vim.act("cmd", %{"command" => "w"}, @content) ==
             {:ok, %{"cmd" => "command", "command" => "w"},
              %{"ran" => "w", "socket" => "/tmp/s.sock"}}

    assert {:error, "vim: keys needs" <> _} = Vim.act("keys", %{"keys" => ""}, @content)
    assert {:error, "vim: cmd needs" <> _} = Vim.act("cmd", %{}, @content)
  end

  test "goto and edit", %{tmp_dir: dir} do
    assert {:ok, %{"cmd" => "command", "command" => "normal! 12Gzz"}, %{"line" => 12}} =
             Vim.act("goto", %{"line" => 12}, @content)

    assert {:error, "vim: goto needs" <> _} = Vim.act("goto", %{"line" => 0}, @content)

    file = Path.join(dir, "b c.txt")

    assert {:ok, %{"cmd" => "command", "command" => "edit " <> escaped}, %{"editing" => ^file}} =
             Vim.act("edit", %{"file" => file}, @content)

    assert escaped == String.replace(file, " ", "\\ ")
    assert {:error, "vim: unknown action \"x\""} = Vim.act("x", %{}, @content)
  end
end
