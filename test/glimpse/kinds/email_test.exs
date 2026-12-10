defmodule Glimpse.Kinds.EmailTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Email

  @moduletag :tmp_dir

  defp file(dir, text) do
    path = Path.join(dir, "mail.txt")
    File.write!(path, text)
    path
  end

  test "sends the header, paragraphs and defaults", %{tmp_dir: dir} do
    path =
      file(dir, "Subject: Hi\nFrom: Ana <a@x.com>\nDate: 2026-12-10T12:11:24Z\n\nOne.\n\nTwo.\n")

    assert Email.validate(%{"path" => path}) ==
             {:ok,
              %{
                "subject" => "Hi",
                "sender" => "Ana",
                "address" => "a@x.com",
                "date" => "2026-12-10T12:11:24Z",
                "paragraphs" => ["One.", "Two."],
                "lines" => 15,
                "size" => 20.0
              }}
  end

  test "takes lines and size; rejects bad ones", %{tmp_dir: dir} do
    path = file(dir, "Subject: S\n\nBody")

    assert {:ok, %{"lines" => 8, "size" => 24.0}} =
             Email.validate(%{"path" => path, "lines" => 8, "size" => 24})

    assert {:error, "email: lines" <> _} = Email.validate(%{"path" => path, "lines" => 2})
    assert {:error, "email: size" <> _} = Email.validate(%{"path" => path, "size" => 80})
  end

  test "rejects missing headers, empty bodies and bad paths", %{tmp_dir: dir} do
    assert {:error, msg} = Email.validate(%{"path" => file(dir, "No headers here")})
    assert msg =~ "Subject:"
    assert {:error, msg} = Email.validate(%{"path" => file(dir, "Subject: S\n\n\n")})
    assert msg =~ "no body"
    assert {:error, msg} = Email.validate(%{"path" => "mail.txt"})
    assert msg =~ "absolute"
    assert {:error, msg} = Email.validate(%{"path" => Path.join(dir, "nope.txt")})
    assert msg =~ "nope.txt"
    assert {:error, _msg} = Email.validate(%{})
  end

  test "actions are over paragraphs" do
    content = %{"paragraphs" => ["a", "b camera"]}

    assert {:ok, %{"item" => 1}, %{"paragraph" => 2}} =
             Email.act("find", %{"text" => "camera"}, content)
  end

  test "meets the Glimpse contract" do
    assert Glimpse.Kinds.check(Email) == :ok
  end
end
