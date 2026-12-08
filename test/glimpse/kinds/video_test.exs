defmodule Glimpse.Kinds.VideoTest do
  # Not async: sets the :executables application env.
  use ExUnit.Case

  alias Glimpse.Kinds.Video

  @moduletag :tmp_dir

  @id "aqz-KE-bpKQ"
  @watch "https://www.youtube.com/watch?v=#{@id}"

  # Fake ffmpeg and yt-dlp, so the tests don't depend on what is installed.
  setup %{tmp_dir: dir} do
    tools =
      Map.new(["ffmpeg", "yt-dlp"], fn name ->
        path = Path.join(dir, name)
        File.write!(path, "#!/bin/sh\n")
        File.chmod!(path, 0o755)
        {name, path}
      end)

    Application.put_env(:glimpse, :executables, tools)
    on_exit(fn -> Application.delete_env(:glimpse, :executables) end)
    %{tools: tools}
  end

  defp ok(source, extra \\ %{}) do
    assert {:ok, content} = Video.validate(Map.merge(%{"source" => source}, extra))
    content
  end

  defp without_tool(name) do
    tools = Application.get_env(:glimpse, :executables)
    Application.put_env(:glimpse, :executables, Map.put(tools, name, "/nonexistent/#{name}"))
  end

  describe "YouTube" do
    test "accepts the usual link forms, as a watch URL for yt-dlp", %{tools: tools} do
      ytdlp = tools["yt-dlp"]

      for url <- [
            @watch,
            "https://youtube.com/watch?feature=share&v=#{@id}",
            "https://m.youtube.com/watch?v=#{@id}",
            "https://youtu.be/#{@id}",
            "https://www.youtube.com/shorts/#{@id}",
            "https://www.youtube.com/embed/#{@id}",
            "https://www.youtube.com/live/#{@id}",
            "https://www.youtube-nocookie.com/embed/#{@id}"
          ] do
        assert %{"type" => "youtube", "url" => @watch, "start" => 0, "ytdlp" => ^ytdlp} = ok(url),
               url
      end
    end

    test "reads the start time from t or start" do
      assert %{"start" => 90} = ok("https://youtu.be/#{@id}?t=90")
      assert %{"start" => 90} = ok("https://youtu.be/#{@id}?t=90s")
      assert %{"start" => 3723} = ok("#{@watch}&t=1h2m3s")
      assert %{"start" => 42} = ok("https://www.youtube.com/embed/#{@id}?start=42")
    end

    test "rejects links without a video id" do
      for url <- [
            "https://www.youtube.com/",
            "https://youtu.be/",
            "https://www.youtube.com/watch?v=short"
          ] do
        assert {:error, msg} = Video.validate(%{"source" => url}), url
        assert msg =~ "YouTube"
      end
    end

    test "picks up to 720p unless max_height says otherwise" do
      assert %{"max_height" => 720} = ok(@watch)
      assert %{"max_height" => 1080} = ok(@watch, %{"max_height" => 1080})
    end

    test "rejects a bad max_height" do
      for value <- [100, 4320, 720.5, "720"] do
        assert {:error, msg} = Video.validate(%{"source" => @watch, "max_height" => value}),
               inspect(value)

        assert msg =~ "max_height"
      end
    end

    test "needs yt-dlp" do
      without_tool("yt-dlp")
      assert {:error, msg} = Video.validate(%{"source" => @watch})
      assert msg =~ "yt-dlp"
    end
  end

  describe "RTSP" do
    test "accepts rtsp and rtsps URLs and passes the ffmpeg path", %{tools: tools} do
      ffmpeg = tools["ffmpeg"]

      for url <- ["rtsp://192.168.1.20:554/stream1", "rtsps://user:pw@cam.local/live"] do
        assert %{"type" => "rtsp", "url" => ^url, "ffmpeg" => ^ffmpeg} = ok(url)
      end
    end

    test "needs ffmpeg" do
      without_tool("ffmpeg")
      assert {:error, msg} = Video.validate(%{"source" => "rtsp://cam.local/live"})
      assert msg =~ "ffmpeg"
    end

    test "rejects a URL without a host" do
      assert {:error, _} = Video.validate(%{"source" => "rtsp://"})
    end
  end

  describe "direct URLs and files" do
    test "accepts http(s) video and HLS URLs" do
      url = "https://example.com/live/index.m3u8"
      assert %{"type" => "url", "url" => ^url} = content = ok(url)
      refute Map.has_key?(content, "max_height")
    end

    test "accepts an existing video file as a path or file URL", %{tmp_dir: dir} do
      path = Path.join(dir, "my clip.MP4")
      File.write!(path, "not really video; the helper checks content")
      assert %{"type" => "file", "path" => ^path} = ok(path)
      assert %{"type" => "file", "path" => ^path} = ok("file://" <> URI.encode(path))
    end

    test "rejects relative, missing and unsupported files", %{tmp_dir: dir} do
      webm = Path.join(dir, "clip.webm")
      File.write!(webm, "")

      for {source, expected} <- [
            {"clip.mp4", "absolute"},
            {Path.join(dir, "nope.mp4"), "nope.mp4"},
            {webm, ".webm"}
          ] do
        assert {:error, msg} = Video.validate(%{"source" => source})
        assert msg =~ expected
      end
    end

    test "rejects other schemes" do
      assert {:error, msg} = Video.validate(%{"source" => "ftp://example.com/a.mp4"})
      assert msg =~ "source"
    end
  end

  describe "audio and playback options" do
    test "defaults: sound on hover, half volume, no loop" do
      assert %{"audio" => "hover", "volume" => 0.5, "loop" => false} = ok(@watch)
    end

    test "accepts each audio mode, a volume and loop" do
      for audio <- ["always", "hover", "off"] do
        assert %{"audio" => ^audio} = ok(@watch, %{"audio" => audio})
      end

      assert %{"volume" => 1, "loop" => true} = ok(@watch, %{"volume" => 1, "loop" => true})
      assert %{"volume" => 0} = ok(@watch, %{"volume" => 0})
    end

    test "rejects bad values" do
      for {key, value} <- [
            {"audio", "loud"},
            {"volume", 1.5},
            {"volume", -0.1},
            {"volume", "half"},
            {"loop", "yes"}
          ] do
        assert {:error, msg} = Video.validate(%{"source" => @watch, key => value}),
               inspect({key, value})

        assert msg =~ key
      end
    end
  end

  test "source is required" do
    assert {:error, msg} = Video.validate(%{})
    assert msg =~ "source"
  end

  test "rejects unknown keys" do
    assert {:error, msg} = Video.validate(%{"source" => @watch, "speed" => 2})
    assert msg =~ "speed"
  end
end
