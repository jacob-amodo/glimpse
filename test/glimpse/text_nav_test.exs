defmodule Glimpse.TextNavTest do
  use ExUnit.Case, async: true

  alias Glimpse.TextNav

  @texts ["Alpha camera", "Beta", "Gamma CAMERA", "Delta", "Epsilon"]

  defp act(action, params), do: TextNav.act(action, params, @texts, "paragraph", "email")

  test "actions are named for the unit" do
    assert TextNav.actions("paragraph") == [
             {"goto", [], [paragraph: :integer, fraction: :float]},
             {"find", [{"text", :string}], [match: :integer]},
             {"unmark", [], []}
           ]
  end

  test "goto by number or fraction" do
    assert act("goto", %{"paragraph" => 2}) ==
             {:ok, %{"cmd" => "goto", "item" => 1, "marks" => [1]},
              %{"paragraph" => 2, "of" => 5, "text" => "Beta"}}

    assert {:ok, %{"item" => 2}, %{"paragraph" => 3}} = act("goto", %{"fraction" => 0.5})
    assert {:ok, %{"item" => 4}, _result} = act("goto", %{"fraction" => 1})
  end

  test "goto errors name the unit and the glimpse" do
    assert {:error, "email: paragraph must be 1 to 5, got 6"} = act("goto", %{"paragraph" => 6})
    assert {:error, "email: fraction must be 0 to 1" <> _} = act("goto", %{"fraction" => -1})

    assert {:error, "email: goto takes one of --paragraph N or --fraction F"} =
             act("goto", %{"utterance" => 1})

    assert {:error, _message} = act("goto", %{"paragraph" => 1, "fraction" => 0})
  end

  test "find marks all matches, any case, and jumps to the one asked for" do
    assert {:ok, %{"item" => 2, "marks" => [0, 2]},
            %{"matches" => [1, 3], "match" => 2, "paragraph" => 3}} =
             act("find", %{"text" => "camera", "match" => 2})

    assert {:error, "email: no paragraph contains \"zeta\""} = act("find", %{"text" => "zeta"})

    assert {:error, "email: match must be 1 to 2, got 3"} =
             act("find", %{"text" => "camera", "match" => 3})

    assert {:error, "email: find needs some text"} = act("find", %{})
    assert {:error, "email: unknown parameters \"x\""} = act("find", %{"text" => "a", "x" => 1})
  end

  test "unmark and unknown actions" do
    assert act("unmark", %{}) == {:ok, %{"cmd" => "mark", "items" => []}, %{"marks" => 0}}
    assert {:error, "email: unknown action \"play\""} = act("play", %{})
  end
end
