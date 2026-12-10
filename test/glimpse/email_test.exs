defmodule Glimpse.EmailTest do
  use ExUnit.Case, async: true

  alias Glimpse.Email

  defp parse!(text) do
    {:ok, email} = Email.parse(text)
    email
  end

  test "reads Subject, From and Date in any case, then the body" do
    email =
      parse!(
        "subject: Hello\nFROM: Ana Lopez <ana@example.com>\nDate: 2026-12-10T12:11:24Z\nTo: bo@example.com\n\nHi Bo.\n"
      )

    assert email.subject == "Hello"
    assert email.sender == "Ana Lopez"
    assert email.address == "ana@example.com"
    assert email.date == ~U[2026-12-10 12:11:24Z]
    assert email.paragraphs == ["Hi Bo."]
  end

  test "folded headers continue the line above" do
    assert parse!("Subject: A long\n  subject line\n\nBody").subject == "A long subject line"
  end

  test "sender forms" do
    assert {"Ana", "a@x.com"} = sender("\"Ana\" <a@x.com>")
    assert {nil, "a@x.com"} = sender("<a@x.com>")
    assert {nil, "a@x.com"} = sender("a@x.com")
    assert {"Ana", nil} = sender("Ana")
    assert {nil, nil} = sender(nil)
  end

  defp sender(from) do
    header = if from, do: "From: #{from}\n", else: ""
    email = parse!("Subject: S\n#{header}\nBody")
    {email.sender, email.address}
  end

  test "RFC 2822 dates, with their offset" do
    assert parse!("Subject: S\nDate: Wed, 10 Dec 2026 13:11:24 +0100\n\nB").date ==
             ~U[2026-12-10 12:11:24Z]

    assert parse!("Subject: S\nDate: 3 Jan 2027 09:05 GMT\n\nB").date == ~U[2027-01-03 09:05:00Z]
  end

  test "an unreadable date is kept as written" do
    assert parse!("Subject: S\nDate: last Tuesday\n\nB").date == "last Tuesday"
  end

  test "a missing subject" do
    assert parse!("From: a@x.com\n\nB").subject == "(no subject)"
  end

  test "needs a header block" do
    assert {:error, message} = Email.parse("Just a body\n\nMore")
    assert message =~ "Subject:"
  end

  test "blank lines separate paragraphs" do
    assert parse!("Subject: S\n\nOne.\n\n\nTwo.\n").paragraphs == ["One.", "Two."]
  end

  test "hard-wrapped lines are joined; short and sentence-ending lines end a paragraph" do
    body = """
    Joe developed a matched filter dashboard in 1.5 days to enhance QFOG image
    visibility.
    A computer vision pipeline automatically detects and fits particle tracks.
    Air current drift in the QFOG channel causes particle tracks to deviate
    from theoretical models.
    """

    assert parse!("Subject: S\n\n" <> body).paragraphs == [
             "Joe developed a matched filter dashboard in 1.5 days to enhance QFOG image visibility.",
             "A computer vision pipeline automatically detects and fits particle tracks.",
             "Air current drift in the QFOG channel causes particle tracks to deviate from theoretical models."
           ]
  end

  test "list items and quotes keep their own lines" do
    body = """
    Here is the list of things we agreed on in the meeting this afternoon, see
    - first item
    - second item
    > quoted reply that is long enough to look like a wrapped line in the mail
    > second quoted line
    """

    assert [_intro, "- first item", "- second item", "> quoted" <> _, "> second quoted line"] =
             parse!("Subject: S\n\n" <> body).paragraphs
  end

  test "short-lined bodies are not joined" do
    assert parse!("Subject: S\n\nHi Tom,\nThanks for that\nCheers").paragraphs ==
             ["Hi Tom,", "Thanks for that", "Cheers"]
  end

  test "drops Gmail's link targets, rule lines and blank-looking lines" do
    body =
      "Roboflow\n( https://roboflow.com/?utm=1 )\n\n\u00A0\n\n" <>
        "****\nProve it works.\n****\n\n" <>
        "Connect Claude\n( https://claude.ai/x?y=1 ), Cursor\n( https://cursor.com/m ), or Codex\n" <>
        "Read more →\n( https://example.com/a )\n"

    assert parse!("Subject: S\n\n" <> body).paragraphs == [
             "Roboflow",
             "Prove it works.",
             "Connect Claude, Cursor, or Codex",
             "Read more →"
           ]
  end
end
