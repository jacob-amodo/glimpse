defmodule Glimpse.Google.DriveTest do
  use ExUnit.Case

  alias Glimpse.Google.Drive
  alias Glimpse.Test.GoogleFake

  @moduletag :tmp_dir

  @id "1AbCdEfGhIjKlMnOp_-q"
  @files %{
    @id => %{name: "clip.mp4", mime_type: "video/mp4", content: "video bytes"},
    "1photoPhotoPhoto" => %{name: "Photo", mime_type: "image/png", content: "png bytes"},
    "1lockedLockedLock" => %{
      name: "locked.png",
      mime_type: "image/png",
      content: "",
      can_download: false
    }
  }

  setup %{tmp_dir: dir} do
    GoogleFake.install(dir, @files)
    GoogleFake.sign_in()
  end

  describe "file_id/1" do
    test "accepts the usual Drive links" do
      for link <- [
            "https://drive.google.com/file/d/#{@id}/view?usp=drivesdk",
            "https://drive.google.com/file/d/#{@id}",
            "https://drive.google.com/file/u/0/d/#{@id}/view",
            "https://drive.google.com/open?id=#{@id}",
            "https://drive.google.com/uc?id=#{@id}&export=download",
            "https://docs.google.com/file/d/#{@id}/preview"
          ] do
        assert Drive.file_id(link) == {:ok, @id}, link
      end
    end

    test "rejects other links" do
      for link <- [
            "https://example.com/file/d/#{@id}",
            "https://drive.google.com/drive/folders/#{@id}",
            "https://drive.google.com/file/d/short",
            "/Users/me/clip.mp4"
          ] do
        assert Drive.file_id(link) == :error, link
      end
    end
  end

  test "metadata" do
    assert Drive.metadata(@id) ==
             {:ok, %{name: "clip.mp4", mime_type: "video/mp4", size_B: 11, can_download: true}}

    assert {:error, message} = Drive.metadata("1missingMissingMissing")
    assert message =~ "can't see it"
  end

  test "check_media wants the right type and a downloadable file" do
    assert {:ok, %{name: "clip.mp4"}} = Drive.check_media(@id, "video")
    assert {:error, message} = Drive.check_media(@id, "image")
    assert message =~ "not a image"
    assert {:error, message} = Drive.check_media("1lockedLockedLock", "image")
    assert message =~ "turned off downloads"
  end

  test "download_image saves the file with an extension for its type", %{tmp_dir: dir} do
    assert {:ok, path} = Drive.download_image("1photoPhotoPhoto")
    assert path == Path.join([dir, "drive-cache", "1photoPhotoPhoto.png"])
    assert File.read!(path) == "png bytes"
  end

  test "account_email" do
    assert Drive.account_email("access-9") == {:ok, "user@example.com"}
    assert {:error, _message} = Drive.account_email("bad-token")
  end

  test "requests carry the access token" do
    {:ok, _meta} = Drive.metadata(@id)
    {:get, _url, headers, nil} = List.last(GoogleFake.calls())
    assert {"authorization", "Bearer access-1"} in headers
  end
end
