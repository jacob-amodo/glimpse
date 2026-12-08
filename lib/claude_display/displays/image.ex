defmodule ClaudeDisplay.Displays.Image do
  @moduledoc """
  Image display: a borderless window showing one image file, scaled to the
  window while keeping its aspect ratio.

  Parameters: `"path"` (required), an absolute path to an existing PNG, JPEG,
  GIF, TIFF, BMP, HEIC or WebP file.
  """

  @behaviour ClaudeDisplay.Display

  @impl true
  def kind, do: "image"

  @impl true
  def helper, do: "image-display"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: []

  @impl true
  def validate(_params), do: raise("not implemented")
end
