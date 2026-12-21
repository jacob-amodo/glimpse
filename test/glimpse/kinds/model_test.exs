defmodule Glimpse.Kinds.ModelTest do
  use ExUnit.Case, async: false

  alias Glimpse.Kinds.Model

  @moduletag :tmp_dir

  setup do
    on_exit(fn -> Application.delete_env(:glimpse, :executables) end)
  end

  defp file(dir, name, bytes \\ "solid x\nendsolid x\n") do
    path = Path.join(dir, name)
    File.write!(path, bytes)
    path
  end

  test "an STL is read by the helper itself", %{tmp_dir: dir} do
    path = file(dir, "Bracket v2.STL")

    assert Model.validate(%{"path" => path}) ==
             {:ok, %{"path" => path, "name" => "Bracket v2", "format" => "stl", "spin" => false}}
  end

  test "a STEP file gets uv and the meshing script", %{tmp_dir: dir} do
    Application.put_env(:glimpse, :executables, %{"uv" => "/bin/sh"})

    for name <- ["part.step", "part.STP"] do
      assert {:ok, %{"format" => "step", "spin" => true, "mesher" => mesher}} =
               Model.validate(%{"path" => file(dir, name), "spin" => true})

      assert mesher["uv"] == "/bin/sh"
      assert String.ends_with?(mesher["script"], "priv/scripts/step_mesh.py")
    end
  end

  test "a STEP file needs uv", %{tmp_dir: dir} do
    Application.put_env(:glimpse, :executables, %{"uv" => Path.join(dir, "no-uv")})

    assert {:error, "model: STEP files need uv" <> _} =
             Model.validate(%{"path" => file(dir, "p.step")})
  end

  test "rejects other files and parameters", %{tmp_dir: dir} do
    for {params, expected} <- [
          {%{}, "path is required"},
          {%{"path" => "part.stl"}, "absolute"},
          {%{"path" => file(dir, "part.obj")}, "not an STL or STEP"},
          {%{"path" => Path.join(dir, "gone.stl")}, "cannot read"},
          {%{"path" => file(dir, "empty.stl", "")}, "empty"},
          {%{"path" => file(dir, "a.stl"), "spin" => "yes"}, "spin"},
          {%{"path" => file(dir, "b.stl"), "colour" => "red"}, "unknown parameters"}
        ] do
      assert {:error, "model: " <> message} = Model.validate(params)
      assert message =~ expected
    end
  end

  test "view and spin" do
    assert Model.act("view", %{"view" => "top"}, %{}) ==
             {:ok, %{"cmd" => "view", "view" => "top"}, %{"view" => "top"}}

    assert {:error, "model: view is one of" <> _} = Model.act("view", %{"view" => "under"}, %{})
    assert {:error, _} = Model.act("view", %{}, %{})

    assert Model.act("spin", %{}, %{}) ==
             {:ok, %{"cmd" => "spin", "on" => true}, %{"spinning" => true}}

    assert Model.act("spin", %{"stop" => true}, %{}) ==
             {:ok, %{"cmd" => "spin", "on" => false}, %{"spinning" => false}}

    assert {:error, "model: unknown action" <> _} = Model.act("zoom", %{}, %{})
  end
end
