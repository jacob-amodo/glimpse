defmodule Glimpse.Kinds.Video do
  @moduledoc """
  Video glimpse: plays a video in a borderless window, with a blinking
  "LOADING" overlay until the first frame.

  Parameters:

    * `"source"` (required), one of:
      * a Google Drive link (`drive.google.com/file/d/ID/...`), streamed
        through `Glimpse.Google.DriveProxy` (needs `glimpse drive login`);
      * a YouTube link (`youtube.com/watch?v=`, `youtu.be/`, `/shorts/`,
        `/embed/`, `/live/`), optionally with `t=` or `start=` (needs yt-dlp);
      * an `rtsp://` or `rtsps://` stream (needs ffmpeg; no sound);
      * any other `http(s)` URL of a video file or HLS stream;
      * a local MP4, M4V, MOV or 3GP file, as an absolute path or `file://` URL.
    * `"audio"`: when the sound plays: `"always"`, `"hover"` (only while the
      pointer is over the window; the default) or `"off"`.
    * `"volume"`: 0 to 1, default 0.5.
    * `"loop"`: boolean, default `false`.
    * `"max_height"`: highest YouTube resolution to pick, in pixels (144 to
      2160), default 720. Higher takes longer to start and needs no more for
      a small window.

  Tools are found with `Glimpse.Paths.executable/1`. Content sent to the
  helper: `"type"` and its fields, plus `"audio"`, `"volume"` and `"loop"`:

      %{"type" => "youtube", "url" => "https://www.youtube.com/watch?v=...", "start" => 0, "max_height" => 720, "ytdlp" => "/path/to/yt-dlp"}
      %{"type" => "rtsp", "url" => "rtsp://...", "ffmpeg" => "/usr/local/bin/ffmpeg"}
      %{"type" => "url", "url" => "https://..."}
      %{"type" => "file", "path" => "/abs/clip.mp4"}
  """

  @behaviour Glimpse

  alias Glimpse.Google.{Drive, DriveProxy}
  alias Glimpse.Paths

  @keys ~w(source audio volume loop max_height)
  @audio_modes ~w(always hover off)
  @default_volume 0.5
  @default_max_height 720
  @extensions ~w(.mp4 .m4v .mov .3gp)
  @youtube_hosts ~w(youtube.com www.youtube.com m.youtube.com music.youtube.com youtube-nocookie.com www.youtube-nocookie.com)
  @youtube_id ~r/^[A-Za-z0-9_-]{11}$/

  @impl true
  def name, do: "video"

  @impl true
  def description,
    do:
      "Plays a video in a borderless window: a YouTube link, a Google Drive link, a local video file " <>
        "(MP4, MOV, M4V), an RTSP camera stream, or an http(s) video or HLS URL. " <>
        "Shows a blinking LOADING overlay until the first frame. Sound plays always, " <>
        "only on hover (default) or never (--audio), at half volume by default (--volume). " <>
        "YouTube plays at up to 720p unless --max-height says otherwise."

  @impl true
  def tags,
    do:
      ~w(video movie clip film youtube drive gdrive stream streaming rtsp camera cctv webcam live) ++
        ~w(footage recording playback mp4 mov m4v hls)

  @impl true
  def helper, do: "video-glimpse"

  @impl true
  def cli_args, do: [{"source", :url}]

  @impl true
  def cli_switches, do: [audio: :string, volume: :float, loop: :boolean, max_height: :integer]

  @impl true
  def validate(%{"source" => source} = params) when is_binary(source) do
    with :ok <- no_extra_keys(params),
         {:ok, content} <- source(source),
         {:ok, audio} <- audio(Map.get(params, "audio", "hover")),
         {:ok, volume} <- volume(Map.get(params, "volume", @default_volume)),
         {:ok, loop} <- boolean(params, "loop"),
         {:ok, max_height} <- max_height(Map.get(params, "max_height", @default_max_height)) do
      content =
        if content["type"] == "youtube",
          do: Map.put(content, "max_height", max_height),
          else: content

      {:ok, Map.merge(content, %{"audio" => audio, "volume" => volume, "loop" => loop})}
    end
  end

  def validate(_params),
    do: {:error, "video: source is required (a YouTube link, rtsp:// URL or video file)"}

  defp no_extra_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "video: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp source("file://" <> encoded), do: local_file(URI.decode(encoded))

  defp source(source) do
    uri = URI.parse(source)

    cond do
      uri.scheme == nil -> local_file(source)
      not has_host?(uri) -> bad_source(source)
      match?({:ok, _id}, Drive.file_id(source)) -> drive(source)
      youtube?(uri) -> youtube(uri)
      uri.scheme in ["rtsp", "rtsps"] -> rtsp(source)
      uri.scheme in ["http", "https"] -> {:ok, %{"type" => "url", "url" => source}}
      true -> bad_source(source)
    end
  end

  defp has_host?(%URI{host: host}), do: host not in [nil, ""]

  # The helper plays the proxy's local URL like any other http URL.
  defp drive(source) do
    with {:ok, id} <- Drive.file_id(source),
         {:ok, _metadata} <- Drive.check_media(id, "video"),
         {:ok, url} <- DriveProxy.url(id) do
      {:ok, %{"type" => "url", "url" => url}}
    end
  end

  defp bad_source(source),
    do:
      {:error,
       "video: source must be a YouTube link, rtsp(s):// or http(s):// URL, or a file path, got #{inspect(source)}"}

  defp youtube?(%URI{scheme: scheme, host: host}),
    do: scheme in ["http", "https"] and (host in @youtube_hosts or host == "youtu.be")

  defp youtube(uri) do
    query = URI.decode_query(uri.query || "")
    id = youtube_id(uri, query)

    cond do
      not (is_binary(id) and id =~ @youtube_id) ->
        {:error, "video: no YouTube video id in #{URI.to_string(uri)}"}

      ytdlp = Paths.executable("yt-dlp") ->
        {:ok,
         %{
           "type" => "youtube",
           "url" => "https://www.youtube.com/watch?v=" <> id,
           "start" => start(query),
           "ytdlp" => ytdlp
         }}

      true ->
        {:error, "video: YouTube needs yt-dlp, not found in PATH, ~/.local/bin or /usr/local/bin"}
    end
  end

  defp youtube_id(uri, query) do
    case {uri.host, String.split(uri.path || "", "/", trim: true)} do
      {"youtu.be", [id | _]} -> id
      {_host, ["watch"]} -> query["v"]
      {_host, [kind, id | _]} when kind in ["shorts", "embed", "live", "v"] -> id
      _other -> nil
    end
  end

  # "90", "90s" or "1h2m3s"; anything else starts at 0.
  defp start(query) do
    value = query["t"] || query["start"] || ""

    case Regex.run(~r/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s?)?$/, value) do
      nil ->
        0

      [_all | parts] ->
        [hours, minutes, seconds] = parts ++ List.duplicate("", 3 - length(parts))
        to_int(hours) * 3600 + to_int(minutes) * 60 + to_int(seconds)
    end
  end

  defp to_int(""), do: 0
  defp to_int(digits), do: String.to_integer(digits)

  defp rtsp(url) do
    case Paths.executable("ffmpeg") do
      nil ->
        {:error,
         "video: rtsp streams need ffmpeg, not found in PATH, ~/.local/bin or /usr/local/bin"}

      ffmpeg ->
        {:ok, %{"type" => "rtsp", "url" => url, "ffmpeg" => ffmpeg}}
    end
  end

  defp local_file(path) do
    extension = path |> Path.extname() |> String.downcase()

    cond do
      Path.type(path) != :absolute ->
        {:error, "video: file path must be absolute, got #{path}"}

      extension not in @extensions ->
        {:error,
         "video: unsupported file type #{inspect(extension)} (supported: #{Enum.join(@extensions, " ")})"}

      true ->
        case File.stat(path) do
          {:ok, %File.Stat{type: :regular}} ->
            {:ok, %{"type" => "file", "path" => path}}

          {:ok, _stat} ->
            {:error, "video: not a regular file: #{path}"}

          {:error, reason} ->
            {:error, "video: cannot read #{path}: #{:file.format_error(reason)}"}
        end
    end
  end

  defp audio(mode) when mode in @audio_modes, do: {:ok, mode}

  defp audio(mode),
    do:
      {:error,
       "video: audio must be one of #{Enum.join(@audio_modes, ", ")}, got #{inspect(mode)}"}

  defp volume(value) when is_number(value) and value >= 0 and value <= 1, do: {:ok, value}

  defp volume(value),
    do: {:error, "video: volume must be a number from 0 to 1, got #{inspect(value)}"}

  defp max_height(value) when is_integer(value) and value >= 144 and value <= 2160,
    do: {:ok, value}

  defp max_height(value),
    do:
      {:error, "video: max_height must be a whole number from 144 to 2160, got #{inspect(value)}"}

  defp boolean(params, key) do
    case Map.get(params, key, false) do
      value when is_boolean(value) -> {:ok, value}
      _other -> {:error, "video: #{key} must be true or false"}
    end
  end
end
