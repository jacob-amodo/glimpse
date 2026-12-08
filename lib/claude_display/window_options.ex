defmodule ClaudeDisplay.WindowOptions do
  @moduledoc """
  Window parameters shared by every display kind: position, size, stacking and
  title. Coordinates and sizes are in screen points; `x`/`y` place the window's
  top-left corner relative to the top-left of the main screen.

  Omitted size: the helper uses the content's natural size, shrunk to fit 80 %
  of the screen. One of width/height given: the other keeps the aspect ratio.
  Omitted position: centred.
  """

  @keys ~w(x y width height on_top title)

  @typedoc "Validated options, string keys, only the keys that were given."
  @type t :: %{optional(String.t()) => number() | boolean() | String.t()}

  @doc "The parameter names this module owns."
  @spec keys() :: [String.t()]
  def keys, do: @keys

  @doc """
  Splits `params` into `{window_params, content_params}` by `keys/0`.

      iex> ClaudeDisplay.WindowOptions.split(%{"x" => 1, "path" => "/a.png"})
      {%{"x" => 1}, %{"path" => "/a.png"}}
  """
  @spec split(map()) :: {map(), map()}
  def split(params), do: Map.split(params, @keys)

  @doc """
  Validates window parameters: `x`, `y` any number; `width`, `height` positive
  numbers; `on_top` boolean; `title` string. Rejects unknown keys.
  """
  @spec validate(map()) :: {:ok, t()} | {:error, String.t()}
  def validate(params) do
    case Enum.find(params, fn {key, value} -> not valid?(key, value) end) do
      nil -> {:ok, params}
      {key, value} -> {:error, message(key, value)}
    end
  end

  defp valid?(key, value) when key in ["x", "y"], do: is_number(value)
  defp valid?(key, value) when key in ["width", "height"], do: is_number(value) and value > 0
  defp valid?("on_top", value), do: is_boolean(value)
  defp valid?("title", value), do: is_binary(value)
  defp valid?(_key, _value), do: false

  defp message(key, value) when key in @keys,
    do: "#{key}: invalid value #{inspect(value)} (#{expected(key)})"

  defp message(key, _value),
    do: "unknown window option #{inspect(key)} (known: #{Enum.join(@keys, ", ")})"

  defp expected(key) when key in ["x", "y"], do: "expected a number"
  defp expected(key) when key in ["width", "height"], do: "expected a positive number"
  defp expected("on_top"), do: "expected true or false"
  defp expected("title"), do: "expected a string"
end
