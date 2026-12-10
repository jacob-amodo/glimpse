defmodule Glimpse.Google.LoginTest do
  use ExUnit.Case

  alias Glimpse.Google.{Login, Token}
  alias Glimpse.Test.{GoogleFake, MemorySecrets}

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    GoogleFake.install(dir)
    :ok = Glimpse.Http.start()
  end

  # Plays the browser: follows the sign-in URL's redirect with `answer`.
  defp browser(answer) do
    fn url ->
      query = URI.decode_query(URI.parse(url).query)
      params = answer.(query["state"])
      redirect = query["redirect_uri"] <> "/?" <> URI.encode_query(params)

      Task.start(fn ->
        # A favicon request first, as browsers do; it must be ignored.
        :httpc.request(:get, {to_charlist(query["redirect_uri"] <> "/favicon.ico"), []}, [], [])
        :httpc.request(:get, {to_charlist(redirect), []}, [], [])
      end)

      :ok
    end
  end

  test "signs in and stores the refresh token" do
    assert {:ok, %{email: "user@example.com"}} =
             Login.run(open_browser: browser(&%{"code" => "good-code", "state" => &1}))

    assert Token.signed_in?()
    assert {:ok, "refresh-1"} = MemorySecrets.get("google-refresh-token")
  end

  test "a refused sign-in is an error" do
    assert {:error, message} =
             Login.run(open_browser: browser(fn _state -> %{"error" => "access_denied"} end))

    assert message =~ "access_denied"
    refute Token.signed_in?()
  end

  test "an answer for another request is rejected" do
    assert {:error, message} =
             Login.run(
               open_browser:
                 browser(fn _state -> %{"code" => "good-code", "state" => "forged"} end)
             )

    assert message =~ "doesn't match"
  end

  test "times out without an answer" do
    assert {:error, message} = Login.run(open_browser: fn _url -> :ok end, timeout_ms: 200)
    assert message =~ "timed out"
  end
end
