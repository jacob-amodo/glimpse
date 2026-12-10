defmodule Glimpse.Links do
  @moduledoc """
  Which glimpse opens a link the user clicked in a glimpse.

    * YouTube links, video URLs and video files: the video glimpse.
    * Image files: the image glimpse.
    * Other `http(s)` URLs, and HTML, SVG, PDF, XML and .txt files: the web
      glimpse.

  Other files (source code, Markdown...) have no glimpse yet.

  Files are absolute paths or `file://` URLs. A path that does not exist is
  tried without a `:line[:column]` or `#fragment` suffix (as in
  `lib/x.ex:42`). Folders and other schemes (`mailto:`...) are not opened.
  """

  require Logger

  @image_extensions ~w(.png .jpg .jpeg .gif .tif .tiff .bmp .heic .webp)
  @video_extensions ~w(.mp4 .m4v .mov .3gp .m3u8)
  # Files WebKit shows itself.
  @web_extensions ~w(.html .htm .xhtml .svg .pdf .xml .txt)
  @youtube_hosts ~w(youtube.com www.youtube.com m.youtube.com music.youtube.com youtu.be)

  @doc """
  The glimpse kind, its parameters and a window title for `url`.

      iex> Glimpse.Links.target("https://youtu.be/abc")
      {:ok, "video", %{"source" => "https://youtu.be/abc"}, "youtu.be"}
  """
  @spec target(String.t()) :: {:ok, String.t(), map(), String.t()} | {:error, String.t()}
  def target("file://" <> encoded), do: file(URI.decode(encoded))
  def target("/" <> _rest = path), do: file(path)

  def target(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host, path: path}
      when scheme in ["http", "https"] and host not in [nil, ""] ->
        if host in @youtube_hosts or extension(path || "") in @video_extensions,
          do: {:ok, "video", %{"source" => url}, host},
          else: {:ok, "web", %{"url" => url}, host}

      _other ->
        {:error, "cannot open #{inspect(url)} in a glimpse"}
    end
  end

  @doc """
  Opens `url` in the glimpse `target/1` picks, its top-left corner at `at`
  (`%{"x" => x, "y" => y}`, e.g. near the window the link was in). Runs in
  the background; failures are logged.
  """
  @spec open(String.t(), map()) :: :ok
  def open(url, at) do
    {:ok, _pid} =
      Task.start(fn ->
        with {:ok, kind, params, title} <- target(url),
             {:ok, _info} <-
               Glimpse.Windows.open(kind, params |> Map.merge(at) |> Map.put("title", title)) do
          :ok
        else
          {:error, message} -> Logger.warning("link not opened: #{message}")
        end
      end)

    :ok
  end

  defp file(path) do
    path = existing(path)
    name = Path.basename(path)

    cond do
      File.dir?(path) -> {:error, "#{path} is a folder"}
      not File.regular?(path) -> {:error, "no such file: #{path}"}
      extension(path) in @image_extensions -> {:ok, "image", %{"path" => path}, name}
      extension(path) in @video_extensions -> {:ok, "video", %{"source" => path}, name}
      extension(path) in @web_extensions -> {:ok, "web", %{"url" => path}, name}
      true -> {:error, "no glimpse shows #{name}"}
    end
  end

  defp existing(path) do
    if File.exists?(path),
      do: path,
      else: String.replace(path, ~r/(:\d+(:\d+)?|#.*)$/, "")
  end

  defp extension(path), do: path |> Path.extname() |> String.downcase()
end
