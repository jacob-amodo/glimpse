defmodule Glimpse.Test.GoogleFake do
  @moduledoc """
  Test doubles for the Google Drive pieces: a `.env` file with a made-up
  client, `Glimpse.Test.MemorySecrets` instead of the Keychain, and a fake
  Google HTTP API (the `:http` application env) answering the token, about
  and file endpoints. Every request is recorded; read them with `calls/0`.

  Tests using it can't be async: it sets application env.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Glimpse.Test.MemorySecrets

  @keys [:env_file, :secrets, :memory_secrets, :http, :drive_cache_dir, :fake_google]

  @doc """
  Installs the doubles for one test. `files` maps Drive file ids to
  `%{name:, mime_type:, content:}`, plus optional `can_download: false`.
  """
  @spec install(Path.t(), map()) :: :ok
  def install(dir, files \\ %{}) do
    env_file = Path.join(dir, ".env")

    File.write!(
      env_file,
      "GOOGLE_CLIENT_ID=test-client-id\nGOOGLE_CLIENT_SECRET=test-client-secret\n"
    )

    saved = Map.new(@keys, &{&1, Application.get_env(:glimpse, &1)})

    on_exit(fn ->
      Enum.each(saved, fn
        {key, nil} -> Application.delete_env(:glimpse, key)
        {key, value} -> Application.put_env(:glimpse, key, value)
      end)

      reset_token_cache()
    end)

    Application.put_env(:glimpse, :env_file, env_file)
    Application.put_env(:glimpse, :secrets, MemorySecrets)
    Application.put_env(:glimpse, :memory_secrets, %{})
    Application.put_env(:glimpse, :drive_cache_dir, Path.join(dir, "drive-cache"))
    Application.put_env(:glimpse, :fake_google, %{files: files, calls: [], token_number: 0})
    Application.put_env(:glimpse, :http, &request/4)
    reset_token_cache()
    :ok
  end

  @doc "Stores a refresh token, as after `glimpse drive login`."
  @spec sign_in() :: :ok
  def sign_in, do: MemorySecrets.put("google-refresh-token", "refresh-1")

  @doc "The requests made so far, oldest first, as `{method, url, headers, body}`."
  @spec calls() :: [tuple()]
  def calls, do: Enum.reverse(state().calls)

  @doc "The fake HTTP API. Access tokens are `access-1`, `access-2`, ..."
  @spec request(atom(), String.t(), list(), binary() | nil) :: Glimpse.Http.response()
  def request(method, url, headers, body) do
    update(fn state -> %{state | calls: [{method, url, headers, body} | state.calls]} end)
    uri = URI.parse(url)
    route(method, uri.host, uri.path, URI.decode_query(uri.query || ""), headers, body)
  end

  defp route(:post, "oauth2.googleapis.com", "/token", _query, _headers, body) do
    form = URI.decode_query(body)

    cond do
      form["client_secret"] != "test-client-secret" ->
        json(401, %{"error" => "invalid_client"})

      form["grant_type"] == "authorization_code" and form["code"] == "good-code" ->
        json(200, %{
          "access_token" => next_token(),
          "expires_in" => 3599,
          "refresh_token" => "refresh-1"
        })

      form["grant_type"] == "refresh_token" and form["refresh_token"] == "refresh-1" ->
        json(200, %{"access_token" => next_token(), "expires_in" => 3599})

      true ->
        json(400, %{"error" => "invalid_grant", "error_description" => "Bad Request"})
    end
  end

  defp route(:post, "oauth2.googleapis.com", "/revoke", _query, _headers, _body),
    do: json(200, %{})

  defp route(:get, _host, "/drive/v3/about", _query, headers, _body) do
    with :ok <- authorized(headers),
         do: json(200, %{"user" => %{"emailAddress" => "user@example.com"}})
  end

  defp route(:get, _host, "/drive/v3/files/" <> id, query, headers, _body) do
    with :ok <- authorized(headers) do
      case Map.fetch(state().files, id) do
        :error ->
          json(404, %{"error" => %{"message" => "File not found"}})

        {:ok, file} when query == %{"alt" => "media", "supportsAllDrives" => "true"} ->
          {:ok, 200, [], file.content}

        {:ok, file} ->
          metadata(file)
      end
    end
  end

  defp route(method, host, path, _query, _headers, _body),
    do: raise("fake Google: unexpected #{method} #{host}#{path}")

  defp metadata(file) do
    json(200, %{
      "name" => file.name,
      "mimeType" => file.mime_type,
      "size" => Integer.to_string(byte_size(file.content)),
      "capabilities" => %{"canDownload" => Map.get(file, :can_download, true)}
    })
  end

  defp authorized(headers) do
    case List.keyfind(headers, "authorization", 0) do
      {_name, "Bearer access-" <> _number} -> :ok
      _other -> json(401, %{"error" => %{"message" => "Invalid Credentials"}})
    end
  end

  defp next_token do
    update(fn state -> %{state | token_number: state.token_number + 1} end)
    "access-#{state().token_number}"
  end

  defp json(status, body),
    do: {:ok, status, [{"content-type", "application/json"}], JSON.encode!(body)}

  defp state, do: Application.fetch_env!(:glimpse, :fake_google)
  defp update(fun), do: Application.put_env(:glimpse, :fake_google, fun.(state()))

  defp reset_token_cache do
    if Process.whereis(Glimpse.Google.Token),
      do: :sys.replace_state(Glimpse.Google.Token, fn _cached -> nil end)
  end
end
