defmodule Glimpse.Google.DriveProxyTest do
  use ExUnit.Case

  alias Glimpse.Google.{DriveProxy, Token}
  alias Glimpse.Test.{GoogleFake, MemorySecrets}

  @moduletag :tmp_dir

  @id "1streamStreamStream"

  # Google's side is a local httpd serving a file at the API's media path,
  # with Range support; tokens come from the fake.
  setup %{tmp_dir: dir} do
    GoogleFake.install(dir)
    GoogleFake.sign_in()

    root = Path.join(dir, "upstream")
    File.mkdir_p!(Path.join(root, "drive/v3/files"))
    content = :crypto.strong_rand_bytes(3_000_000)
    File.write!(Path.join(root, "drive/v3/files/#{@id}"), content)

    :ok = Glimpse.Http.start()

    {:ok, httpd} =
      :inets.start(:httpd,
        port: 0,
        server_name: ~c"upstream",
        server_root: to_charlist(root),
        document_root: to_charlist(root),
        bind_address: {127, 0, 0, 1},
        modules: [:mod_alias, :mod_range, :mod_get, :mod_head]
      )

    on_exit(fn -> :inets.stop(:httpd, httpd) end)

    Application.put_env(
      :glimpse,
      :drive_api_base,
      "http://127.0.0.1:#{:httpd.info(httpd)[:port]}"
    )

    on_exit(fn -> Application.delete_env(:glimpse, :drive_api_base) end)

    start_supervised!(DriveProxy)
    {:ok, url} = DriveProxy.url(@id)
    %{url: url, content: content}
  end

  defp get(url, headers \\ []) do
    {:ok, {{_version, status, _reason}, response_headers, body}} =
      :httpc.request(:get, {to_charlist(url), headers}, [], body_format: :binary)

    {status, Map.new(response_headers, fn {k, v} -> {to_string(k), to_string(v)} end), body}
  end

  test "streams the whole file", %{url: url, content: content} do
    assert {200, headers, ^content} = get(url)
    assert headers["content-length"] == "3000000"
  end

  test "passes a byte range through", %{url: url, content: content} do
    assert {206, headers, body} = get(url, [{~c"range", ~c"bytes=1000-1999"}])
    assert body == binary_part(content, 1000, 1000)
    # Passed through as the upstream wrote it (Erlang's httpd writes "bytes=").
    assert headers["content-range"] =~ "1000-1999/3000000"
  end

  test "sends Google the access token", %{url: url} do
    # The token request went to the fake; the media request carried its token.
    assert {200, _headers, _body} = get(url)
    assert [{:post, "https://oauth2.googleapis.com/token", _h, _b}] = GoogleFake.calls()
  end

  test "refuses a wrong secret or a bad id", %{url: url} do
    uri = URI.parse(url)
    assert {404, _headers, _body} = get("http://127.0.0.1:#{uri.port}/wrong-secret/#{@id}")
    assert {404, _headers, _body} = get(url <> "/extra")
    assert {:error, _message} = DriveProxy.url("../etc")
  end

  test "reports a missing sign-in as 401", %{url: url} do
    MemorySecrets.delete("google-refresh-token")
    :sys.replace_state(Token, fn _cached -> nil end)
    assert {401, _headers, body} = get(url)
    assert body =~ "glimpse drive login"
  end

  test "url needs the server running" do
    stop_supervised!(DriveProxy)
    assert {:error, message} = DriveProxy.url(@id)
    assert message =~ "not running"
  end
end
