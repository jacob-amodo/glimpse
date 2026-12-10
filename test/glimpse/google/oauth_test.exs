defmodule Glimpse.Google.OAuthTest do
  # Not async: GoogleFake sets application env.
  use ExUnit.Case

  alias Glimpse.Google.OAuth
  alias Glimpse.Test.GoogleFake

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    GoogleFake.install(dir)
    {:ok, client} = OAuth.client()
    %{client: client}
  end

  test "reads the client from the env file", %{client: client} do
    assert client == %{id: "test-client-id", secret: "test-client-secret"}
  end

  test "a missing env file is an error that names it", %{tmp_dir: dir} do
    Application.put_env(:glimpse, :env_file, Path.join(dir, "missing.env"))
    assert {:error, message} = OAuth.client()
    assert message =~ "missing.env"
  end

  test "the PKCE challenge is the S256 of the verifier" do
    {verifier, challenge} = OAuth.pkce()
    assert byte_size(verifier) >= 43
    assert challenge == Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)
    refute elem(OAuth.pkce(), 0) == verifier
  end

  test "the sign-in URL asks for read-only Drive and a refresh token", %{client: client} do
    url = OAuth.authorize_url(client, "http://127.0.0.1:5000", "challenge", "state-1")
    uri = URI.parse(url)
    query = URI.decode_query(uri.query)

    assert uri.host == "accounts.google.com"

    assert %{
             "client_id" => "test-client-id",
             "redirect_uri" => "http://127.0.0.1:5000",
             "scope" => "https://www.googleapis.com/auth/drive.readonly",
             "code_challenge" => "challenge",
             "code_challenge_method" => "S256",
             "state" => "state-1",
             "access_type" => "offline",
             "response_type" => "code"
           } = query

    refute url =~ "test-client-secret"
  end

  test "exchanges a code for tokens", %{client: client} do
    assert {:ok, %{access_token: "access-1", expires_in_s: 3599, refresh_token: "refresh-1"}} =
             OAuth.exchange_code(client, "good-code", "verifier", "http://127.0.0.1:5000")

    [{:post, _url, _headers, body}] = GoogleFake.calls()

    assert %{"code_verifier" => "verifier", "redirect_uri" => "http://127.0.0.1:5000"} =
             URI.decode_query(body)
  end

  test "refreshes an access token", %{client: client} do
    assert {:ok, %{access_token: "access-1", refresh_token: nil}} =
             OAuth.refresh(client, "refresh-1")
  end

  test "errors carry Google's reason but no secret", %{client: client} do
    assert {:error, message} = OAuth.refresh(client, "revoked-token")
    assert message =~ "invalid_grant"
    refute message =~ "revoked-token"
    refute message =~ "test-client-secret"
  end
end
