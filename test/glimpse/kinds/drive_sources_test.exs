defmodule Glimpse.Kinds.DriveSourcesTest do
  # Drive links in the video and image glimpses. Not async: sets application env.
  use ExUnit.Case

  alias Glimpse.Google.DriveProxy
  alias Glimpse.Kinds.{Image, Video}
  alias Glimpse.Test.{GoogleFake, MemorySecrets}

  @moduletag :tmp_dir

  @video "1videoVideoVideo"
  @image "1imageImageImage"

  setup %{tmp_dir: dir} do
    GoogleFake.install(dir, %{
      @video => %{name: "clip.mp4", mime_type: "video/mp4", content: "video"},
      @image => %{name: "photo.JPG", mime_type: "image/jpeg", content: "jpeg"}
    })

    GoogleFake.sign_in()
    start_supervised!(DriveProxy)
    :ok
  end

  defp link(id), do: "https://drive.google.com/file/d/#{id}/view?usp=drivesdk"

  test "a Drive video plays from the proxy" do
    {:ok, url} = DriveProxy.url(@video)

    assert {:ok, %{"type" => "url", "url" => ^url, "audio" => "hover"}} =
             Video.validate(%{"source" => link(@video)})
  end

  test "a Drive image is not a video" do
    assert {:error, message} = Video.validate(%{"source" => link(@image)})
    assert message =~ "not a video"
  end

  test "a Drive image is downloaded, then shown", %{tmp_dir: dir} do
    path = Path.join([dir, "drive-cache", @image <> ".jpg"])
    assert Image.validate(%{"path" => link(@image)}) == {:ok, %{"path" => path}}
    assert File.read!(path) == "jpeg"
  end

  test "without a sign-in, both say how to sign in" do
    MemorySecrets.delete("google-refresh-token")

    for {kind, key} <- [{Video, "source"}, {Image, "path"}] do
      assert {:error, message} = kind.validate(%{key => link(@video)})
      assert message =~ "glimpse drive login"
    end
  end
end
