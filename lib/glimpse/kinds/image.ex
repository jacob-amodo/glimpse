defmodule Glimpse.Kinds.Image do
  @moduledoc """
  Image glimpse: a borderless window showing one image file, scaled to the
  window while keeping its aspect ratio.

  Parameters: `"path"` (required), an absolute path to an existing PNG, JPEG,
  GIF, TIFF, BMP, HEIC or WebP file, or a Google Drive link to one, which is
  downloaded first (needs `glimpse drive login`).
  """

  @behaviour Glimpse

  alias Glimpse.Google.Drive

  @extensions ~w(.png .jpg .jpeg .gif .tif .tiff .bmp .heic .webp)

  @impl true
  def name, do: "image"

  @impl true
  def description,
    do:
      "Shows one image file in a borderless window, scaled to fit while keeping " <>
        "its aspect ratio. Use for photos, screenshots, plots, charts, renders and " <>
        "diagrams saved as PNG, JPEG, GIF, TIFF, BMP, HEIC or WebP, or in Google Drive."

  @impl true
  def tags,
    do:
      ~w(image picture photo screenshot plot chart graph render diagram figure drive gdrive) ++
        ~w(png jpeg jpg gif tiff bmp heic webp)

  @impl true
  def helper, do: "image-glimpse"

  @impl true
  def cli_args, do: [{"path", :url}]

  @impl true
  def cli_switches, do: []

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- no_extra_keys(params),
         {:ok, path} <- local(path),
         :ok <- absolute(path),
         :ok <- supported(path),
         :ok <- regular_file(path) do
      {:ok, %{"path" => path}}
    end
  end

  def validate(_params),
    do: {:error, "image: path is required (an absolute path to an image file)"}

  defp no_extra_keys(params) do
    case Map.keys(params) -- ["path"] do
      [] -> :ok
      extra -> {:error, "image: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp local(path) do
    case Drive.file_id(path) do
      {:ok, id} -> Drive.download_image(id)
      :error -> {:ok, path}
    end
  end

  defp absolute(path) do
    if Path.type(path) == :absolute,
      do: :ok,
      else: {:error, "image: path must be absolute, got #{path}"}
  end

  defp supported(path) do
    extension = path |> Path.extname() |> String.downcase()

    if extension in @extensions,
      do: :ok,
      else:
        {:error,
         "image: unsupported file type #{inspect(extension)} (supported: #{Enum.join(@extensions, " ")})"}
  end

  defp regular_file(path) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular}} -> :ok
      {:ok, _stat} -> {:error, "image: not a regular file: #{path}"}
      {:error, reason} -> {:error, "image: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end
end
