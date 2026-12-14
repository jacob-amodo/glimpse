defmodule Glimpse.MarkdownTest do
  use ExUnit.Case, async: true

  alias Glimpse.Markdown

  doctest Markdown

  defp link(text, url), do: %{"text" => text, "style" => "link", "url" => url}

  test "inline: links, autolinks, bare URLs, images, bold, code; italic markers dropped" do
    assert Markdown.runs(
             "A [site](https://a.org), <https://b.org>, https://c.org/x. " <>
               "![chart](/tmp/c.png) **big** *it* _also_ snake_case ~~gone~~ `x`"
           ) == [
             %{"text" => "A "},
             link("site", "https://a.org"),
             %{"text" => ", "},
             link("https://b.org", "https://b.org"),
             %{"text" => ", "},
             link("https://c.org/x", "https://c.org/x"),
             %{"text" => ". "},
             link("chart", "/tmp/c.png"),
             %{"text" => " "},
             %{"text" => "big", "style" => "bold"},
             %{"text" => " it also snake_case gone "},
             %{"text" => "x", "style" => "code"}
           ]
  end

  test "link targets: relative to base, decoded, anchors are not links" do
    assert Markdown.runs("[a](lib/a%20b.ex:3) [b](#top) [c](mailto:x@y.z)", base: "/repo") == [
             link("a", "/repo/lib/a b.ex:3"),
             %{"text" => " b "},
             link("c", "mailto:x@y.z")
           ]

    assert Markdown.runs("[a](lib/a.ex)") == [link("a", "lib/a.ex")]
  end

  test "blocks: paragraphs, headings, items, tables and code, one per line" do
    markdown = """
    # Title

    First line
    goes on.

    - one
      continued
    2. two
    > quoted

    ---
    | A | B |
    |---|:-:|
    | 1 | **2** |

    ```elixir
    x = 1

    y = 2
    ```
    """

    assert Markdown.runs(markdown) == [
             %{"text" => "Title", "style" => "bold"},
             %{"text" => "\nFirst line goes on.\n• one continued\n2. two\nquoted\nA · B\n1 · "},
             %{"text" => "2", "style" => "bold"},
             %{"text" => "\n"},
             %{"text" => "x = 1", "style" => "code"},
             %{"text" => "\n"},
             %{"text" => "y = 2", "style" => "code"}
           ]
  end

  test "long code blocks are cut" do
    code = Enum.map_join(1..12, "\n", &"line #{&1}")
    runs = Markdown.runs("```\n#{code}\n```")
    assert Markdown.text(runs) == Enum.map_join(1..8, "\n", &"line #{&1}") <> "\n…"
  end

  test "text and truncate" do
    runs = Markdown.runs("abc **def** ghi")
    assert Markdown.text(runs) == "abc def ghi"
    assert Markdown.truncate(runs, 20) == runs

    assert Markdown.truncate(runs, 6) == [
             %{"text" => "abc "},
             %{"text" => "de", "style" => "bold"},
             %{"text" => " …"}
           ]
  end
end
