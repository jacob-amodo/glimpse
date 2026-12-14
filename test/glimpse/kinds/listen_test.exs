defmodule Glimpse.Kinds.ListenTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Listen

  @moduletag :tmp_dir

  test "defaults to the Mac's language, no file, the transcript view" do
    assert Listen.validate(%{}) ==
             {:ok, %{"locale" => nil, "save" => nil, "lines" => 15, "size" => 20.0}}
  end

  test "takes a locale, a file to save to and the view", %{tmp_dir: dir} do
    save = Path.join(dir, "said.txt")

    assert Listen.validate(%{"locale" => "en-GB", "save" => save, "lines" => 6, "size" => 30}) ==
             {:ok, %{"locale" => "en-GB", "save" => save, "lines" => 6, "size" => 30.0}}

    assert {:ok, %{"locale" => "es"}} = Listen.validate(%{"locale" => "es"})
    assert {:ok, %{"locale" => "zh_Hans_CN"}} = Listen.validate(%{"locale" => "zh_Hans_CN"})
  end

  test "rejects bad locales, files and parameters", %{tmp_dir: dir} do
    for {params, expected} <- [
          {%{"locale" => "english please"}, "locale"},
          {%{"locale" => 7}, "locale"},
          {%{"save" => "said.txt"}, "absolute"},
          {%{"save" => dir}, "folder"},
          {%{"save" => Path.join([dir, "nope", "said.txt"])}, "no such folder"},
          {%{"lines" => 2}, "lines"},
          {%{"volume" => 1}, "unknown parameters"}
        ] do
      assert {:error, "listen: " <> message} = Listen.validate(params)
      assert message =~ expected
    end
  end

  test "pause and resume" do
    assert Listen.act("pause", %{}, %{"save" => nil}) ==
             {:ok, %{"cmd" => "pause"}, %{"listening" => false}}

    assert Listen.act("resume", %{}, %{"save" => "/tmp/said.txt"}) ==
             {:ok, %{"cmd" => "resume"}, %{"listening" => true, "save" => "/tmp/said.txt"}}

    assert {:error, _} = Listen.act("pause", %{"now" => true}, %{"save" => nil})
    assert {:error, "listen: unknown action" <> _} = Listen.act("shout", %{}, %{})
  end
end
