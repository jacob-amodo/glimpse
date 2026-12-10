defmodule Glimpse.Google.TokenTest do
  use ExUnit.Case

  alias Glimpse.Google.Token
  alias Glimpse.Test.GoogleFake

  @moduletag :tmp_dir

  setup %{tmp_dir: dir}, do: GoogleFake.install(dir)

  test "not signed in" do
    refute Token.signed_in?()
    assert {:error, message} = Token.access_token()
    assert message =~ "glimpse drive login"
  end

  test "the daemon's cache reuses a token until it nears expiry" do
    GoogleFake.sign_in()
    assert Token.signed_in?()
    assert {:ok, "access-1"} = Token.access_token()
    assert {:ok, "access-1"} = Token.access_token()
    assert length(GoogleFake.calls()) == 1

    # A token a minute from expiry is replaced.
    :sys.replace_state(Token, fn {token, _expires} ->
      {token, System.monotonic_time(:millisecond) + 30_000}
    end)

    assert {:ok, "access-2"} = Token.access_token()
  end

  test "saving a new refresh token drops the cached access token" do
    GoogleFake.sign_in()
    assert {:ok, "access-1"} = Token.access_token()
    :ok = Token.save_refresh_token("refresh-1")
    assert {:ok, "access-2"} = Token.access_token()
  end

  test "a revoked refresh token asks the user to sign in again" do
    :ok = Token.save_refresh_token("revoked")
    assert {:error, message} = Token.access_token()
    assert message =~ "invalid_grant"
    assert message =~ "glimpse drive login"
  end

  test "forget revokes and deletes the refresh token" do
    GoogleFake.sign_in()
    assert :ok = Token.forget()
    refute Token.signed_in?()

    assert [{:post, "https://oauth2.googleapis.com/revoke", _headers, "token=refresh-1"}] =
             GoogleFake.calls()
  end
end
