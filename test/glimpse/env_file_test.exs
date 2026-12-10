defmodule Glimpse.EnvFileTest do
  use ExUnit.Case, async: true

  alias Glimpse.EnvFile

  @moduletag :tmp_dir

  defp write(dir, text) do
    path = Path.join(dir, ".env")
    File.write!(path, text)
    path
  end

  test "reads plain, exported, quoted and commented values", %{tmp_dir: dir} do
    path =
      write(dir, """
      # a comment

      A=plain
      export B=exported
      C="double # not a comment"
      D='single'
      E=value # trailing comment
      """)

    assert EnvFile.fetch(path, ~w(A B C D E)) ==
             {:ok,
              %{
                "A" => "plain",
                "B" => "exported",
                "C" => "double # not a comment",
                "D" => "single",
                "E" => "value"
              }}
  end

  test "returns only the keys asked for", %{tmp_dir: dir} do
    assert EnvFile.fetch(write(dir, "A=1\nB=2\n"), ["A"]) == {:ok, %{"A" => "1"}}
  end

  test "names missing and empty keys, never values", %{tmp_dir: dir} do
    path = write(dir, "PRESENT=hunter2\nEMPTY=\n")
    assert {:error, message} = EnvFile.fetch(path, ~w(PRESENT EMPTY ABSENT))
    assert message =~ "EMPTY, ABSENT"
    refute message =~ "hunter2"
  end

  test "reports an unreadable file", %{tmp_dir: dir} do
    assert {:error, message} = EnvFile.fetch(Path.join(dir, "nope.env"), ["A"])
    assert message =~ "nope.env"
  end
end
