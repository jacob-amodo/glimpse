defmodule Glimpse.Email do
  @moduledoc """
  Reads an email saved as text: a header block, a blank line, the body.

      Subject: Weekly update
      From: Ana Lopez <ana@example.com>
      Date: 2026-12-10T12:11:24Z

      Body text...

  Headers are matched in any case; folded (indented) header lines continue
  the one above; headers other than Subject, From and Date are ignored. The
  date may be ISO 8601 or RFC 2822 (`Wed, 10 Dec 2026 12:11:24 +0000`).

  The body becomes paragraphs, split at blank lines. Plain-text mail is
  often hard-wrapped near 72 characters; in such a body, a line that runs
  close to the longest line and doesn't end a sentence is joined with the
  next. List items (`-`, `*`, `•`, `1.`) and quoted lines (`>`) keep their
  own lines.

  Gmail's plain-text versions of HTML mail are cleaned up: link targets
  written as `( https://... )` are dropped (a line left starting with
  punctuation joins the one above), as are rule lines (`*****`, `-----`)
  and lines holding only spaces, including non-breaking ones.
  """

  @type t :: %{
          subject: String.t(),
          sender: String.t() | nil,
          address: String.t() | nil,
          date: DateTime.t() | String.t() | nil,
          paragraphs: [String.t()]
        }

  @headers ~w(subject from date)
  @months ~w(jan feb mar apr may jun jul aug sep oct nov dec)
  # Bodies whose longest line is shorter than this aren't treated as hard-wrapped.
  @min_wrap_width 60
  # A line this close to the longest one was probably wrapped.
  @wrap_slack 15
  @own_line ~r/\A(?:[-*•]\s|\d+[.)]\s|>)/u
  @link ~r/\s*\(\s*https?:\/\/[^\s)]*\s*\)/u
  @rule ~r/\A\s*(?:[*]{3,}|-{3,}|={3,}|_{3,})\s*\z/u
  @blank ~r/\A[\s\x{00A0}\x{034F}\x{200B}\x{FEFF}]*\z/u
  @joins_previous ~r/\A[,.;:!?)]/u

  @doc """
  Parses `text`. Errors if it doesn't start with a header block holding a
  Subject or From.
  """
  @spec parse(String.t()) :: {:ok, t()} | {:error, String.t()}
  def parse(text) do
    {header_lines, body_lines} =
      text |> String.split(~r/\R/u) |> Enum.split_while(&(String.trim(&1) != ""))

    headers = headers(header_lines)

    if Map.has_key?(headers, "subject") or Map.has_key?(headers, "from") do
      {sender, address} = from(headers["from"])

      {:ok,
       %{
         subject: blank_to(headers["subject"], "(no subject)"),
         sender: sender,
         address: address,
         date: date(headers["date"]),
         paragraphs: paragraphs(body_lines)
       }}
    else
      {:error, "start the file with Subject:, From: and Date: lines, then a blank line"}
    end
  end

  defp headers(lines) do
    lines
    |> Enum.reduce([], fn
      " " <> _ = line, [{key, value} | rest] -> [{key, value <> " " <> String.trim(line)} | rest]
      "\t" <> _ = line, [{key, value} | rest] -> [{key, value <> " " <> String.trim(line)} | rest]
      line, acc -> header(line, acc)
    end)
    |> Enum.reverse()
    |> Enum.filter(fn {key, _value} -> key in @headers end)
    |> Map.new()
  end

  defp header(line, acc) do
    case String.split(line, ":", parts: 2) do
      [key, value] -> [{key |> String.trim() |> String.downcase(), String.trim(value)} | acc]
      _not_a_header -> acc
    end
  end

  defp blank_to(nil, default), do: default
  defp blank_to("", default), do: default
  defp blank_to(value, _default), do: value

  # "Name <address>", "\"Name\" <address>" or a bare address.
  defp from(nil), do: {nil, nil}

  defp from(value) do
    case Regex.run(~r/\A(.*?)\s*<([^>]+)>\s*\z/u, value) do
      [_all, "", address] -> {nil, address}
      [_all, name, address] -> {String.trim(name, "\""), address}
      nil -> if value =~ "@", do: {nil, value}, else: {value, nil}
    end
  end

  defp date(nil), do: nil

  defp date(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      {:error, _reason} -> rfc2822(value) || value
    end
  end

  defp rfc2822(value) do
    pattern =
      ~r/(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|GMT|UTC|Z)?/

    with [_all, day, month, year, hour, minute | rest] <- Regex.run(pattern, value),
         month when is_integer(month) <-
           Enum.find_index(@months, &(&1 == String.downcase(month))),
         {:ok, naive} <-
           NaiveDateTime.new(
             String.to_integer(year),
             month + 1,
             String.to_integer(day),
             String.to_integer(hour),
             String.to_integer(minute),
             seconds(rest)
           ) do
      naive |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(-offset_s(rest), :second)
    else
      _unparsable -> nil
    end
  end

  defp seconds([s | _rest]) when s != "", do: String.to_integer(s)
  defp seconds(_none), do: 0

  defp offset_s([_seconds, <<sign, h::binary-size(2), m::binary-size(2)>>])
       when sign in [?+, ?-] do
    s = (String.to_integer(h) * 60 + String.to_integer(m)) * 60
    if sign == ?-, do: -s, else: s
  end

  defp offset_s(_utc), do: 0

  defp paragraphs(lines) do
    lines =
      lines
      |> Enum.map(&String.replace(&1, @link, ""))
      |> Enum.reject(&(&1 =~ @rule))
      |> Enum.map(&if(&1 =~ @blank, do: "", else: String.trim_trailing(&1)))

    width = lines |> Enum.map(&String.length/1) |> Enum.max(fn -> 0 end)
    wrapped? = width >= @min_wrap_width

    lines
    |> Enum.chunk_by(&(&1 == ""))
    |> Enum.reject(&(hd(&1) == ""))
    |> Enum.flat_map(&unwrap(&1, wrapped?, width))
  end

  # Keeps each paragraph with its last physical line, which decides whether
  # the next line continues it.
  defp unwrap(block, wrapped?, width) do
    block
    |> Enum.map(&String.trim/1)
    |> Enum.reduce([], fn
      line, [{text, last} | rest] = acc ->
        cond do
          line =~ @joins_previous ->
            [{text <> line, last <> line} | rest]

          wrapped? and continues?(last, width) and not (line =~ @own_line) ->
            [{text <> " " <> line, line} | rest]

          true ->
            [{line, line} | acc]
        end

      line, [] ->
        [{line, line}]
    end)
    |> Enum.reverse()
    |> Enum.map(&elem(&1, 0))
  end

  # A line that ran to near the wrap width without ending a sentence.
  defp continues?(line, width),
    do: String.length(line) >= width - @wrap_slack and not (line =~ ~r/[.!?:]\z/u)
end
