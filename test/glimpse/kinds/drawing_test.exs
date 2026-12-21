defmodule Glimpse.Kinds.DrawingTest do
  use ExUnit.Case, async: false

  alias Glimpse.Kinds.Drawing

  @moduletag :tmp_dir

  setup do
    Application.put_env(:glimpse, :executables, %{"uv" => "/bin/sh"})
    on_exit(fn -> Application.delete_env(:glimpse, :executables) end)
  end

  defp file(dir, name, bytes \\ "ISO-10303-21;") do
    path = Path.join(dir, name)
    File.write!(path, bytes)
    path
  end

  test "a STEP file gets uv and the projection script", %{tmp_dir: dir} do
    for name <- ["part.step", "part.STP"] do
      path = file(dir, name)

      assert {:ok, %{"path" => ^path, "hidden" => false, "projector" => projector}} =
               Drawing.validate(%{"path" => path})

      assert projector["uv"] == "/bin/sh"
      assert String.ends_with?(projector["script"], "priv/scripts/step_views.py")
    end

    assert {:ok, %{"hidden" => true}} =
             Drawing.validate(%{"path" => file(dir, "h.step"), "hidden" => true})
  end

  test "needs uv", %{tmp_dir: dir} do
    Application.put_env(:glimpse, :executables, %{"uv" => Path.join(dir, "no-uv")})

    assert {:error, "drawing: STEP files need uv" <> _} =
             Drawing.validate(%{"path" => file(dir, "p.step")})
  end

  test "rejects other files and parameters", %{tmp_dir: dir} do
    for {params, expected} <- [
          {%{}, "path is required"},
          {%{"path" => "part.step"}, "absolute"},
          {%{"path" => file(dir, "part.stl")}, "not a STEP"},
          {%{"path" => Path.join(dir, "gone.step")}, "cannot read"},
          {%{"path" => file(dir, "empty.step", "")}, "empty"},
          {%{"path" => file(dir, "a.step"), "hidden" => "yes"}, "hidden"},
          {%{"path" => file(dir, "b.step"), "scale" => 2}, "unknown parameters"}
        ] do
      assert {:error, "drawing: " <> message} = Drawing.validate(params)
      assert message =~ expected
    end
  end

  test "hidden lines and focus" do
    assert Drawing.act("hidden", %{}, %{}) ==
             {:ok, %{"cmd" => "hidden", "on" => true}, %{"hidden" => true}}

    assert Drawing.act("hidden", %{"off" => true}, %{}) ==
             {:ok, %{"cmd" => "hidden", "on" => false}, %{"hidden" => false}}

    assert {:error, _} = Drawing.act("hidden", %{"x" => 1}, %{})

    assert Drawing.act("focus", %{"view" => "top"}, %{}) ==
             {:ok, %{"cmd" => "focus", "view" => "top"}, %{"focus" => "top"}}

    assert {:error, "drawing: focus is one of" <> _} =
             Drawing.act("focus", %{"view" => "side"}, %{})

    assert {:error, "drawing: unknown action" <> _} = Drawing.act("zoom", %{}, %{})
  end
end
