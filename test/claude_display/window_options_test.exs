defmodule ClaudeDisplay.WindowOptionsTest do
  use ExUnit.Case, async: true
  doctest ClaudeDisplay.WindowOptions

  alias ClaudeDisplay.WindowOptions

  test "accepts every known option" do
    params = %{
      "x" => -10,
      "y" => 20.5,
      "width" => 300,
      "height" => 200,
      "on_top" => true,
      "title" => "t"
    }

    assert WindowOptions.validate(params) == {:ok, params}
  end

  test "accepts no options" do
    assert WindowOptions.validate(%{}) == {:ok, %{}}
  end

  test "rejects non-positive or non-numeric sizes" do
    assert {:error, msg} = WindowOptions.validate(%{"width" => 0})
    assert msg =~ "width"
    assert {:error, _} = WindowOptions.validate(%{"height" => -1})
    assert {:error, _} = WindowOptions.validate(%{"x" => "3"})
  end

  test "rejects wrong types for on_top and title" do
    assert {:error, msg} = WindowOptions.validate(%{"on_top" => "yes"})
    assert msg =~ "on_top"
    assert {:error, _} = WindowOptions.validate(%{"title" => 5})
  end

  test "rejects unknown keys" do
    assert {:error, msg} = WindowOptions.validate(%{"colour" => "red"})
    assert msg =~ "colour"
  end
end
