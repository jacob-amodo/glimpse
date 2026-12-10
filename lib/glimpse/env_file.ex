defmodule Glimpse.EnvFile do
  @moduledoc """
  Reads `KEY=VALUE` lines from a `.env` file. Values are secrets: nothing here
  logs them or puts them in an error message.
  """

  @doc """
  The values of `keys` in the file at `path`. Accepts blank lines, `#`
  comments, an `export ` prefix and values in single or double quotes. A key
  with an empty value counts as missing. Errors name the file and the missing
  keys, never a value.
  """
  @spec fetch(Path.t(), [String.t()]) :: {:ok, %{String.t() => String.t()}} | {:error, String.t()}
  def fetch(path, keys) do
    case File.read(path) do
      {:ok, text} ->
        values = parse(text)

        case Enum.reject(keys, &Map.has_key?(values, &1)) do
          [] -> {:ok, Map.take(values, keys)}
          missing -> {:error, "#{path} has no #{Enum.join(missing, ", ")}"}
        end

      {:error, reason} ->
        {:error, "cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp parse(text) do
    text
    |> String.split(~r/\R/)
    |> Enum.flat_map(&parse_line/1)
    |> Map.new()
  end

  defp parse_line(line) do
    line = line |> String.trim() |> String.replace_prefix("export ", "")

    with false <- line == "" or String.starts_with?(line, "#"),
         [key, value] <- String.split(line, "=", parts: 2),
         value when value != "" <- unquote_value(String.trim(value)) do
      [{String.trim(key), value}]
    else
      _blank_comment_or_empty -> []
    end
  end

  defp unquote_value(<<quote, rest::binary>> = value) when quote in [?", ?'] do
    case :binary.split(rest, <<quote>>) do
      [inner, _after] -> inner
      [_unterminated] -> value
    end
  end

  defp unquote_value(value), do: value |> String.split(" #", parts: 2) |> hd() |> String.trim()
end
