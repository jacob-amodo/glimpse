defmodule Glimpse.Google.OAuth do
  @moduledoc """
  Google OAuth 2.0 for an installed app (a "Desktop app" client), with PKCE,
  asking for read-only Drive access. The client id and secret are read from
  the `.env` file at `Glimpse.Paths.env_file/0` (`GOOGLE_CLIENT_ID`,
  `GOOGLE_CLIENT_SECRET`) each time they are needed; they never appear in
  logs or errors.
  """

  alias Glimpse.{EnvFile, Http, Paths}

  @auth_url "https://accounts.google.com/o/oauth2/v2/auth"
  @token_url "https://oauth2.googleapis.com/token"
  @revoke_url "https://oauth2.googleapis.com/revoke"
  @scope "https://www.googleapis.com/auth/drive.readonly"
  @form [{"content-type", "application/x-www-form-urlencoded"}]

  @type client :: %{id: String.t(), secret: String.t()}
  @typedoc "`refresh_token` only comes from `exchange_code/4`."
  @type tokens :: %{
          access_token: String.t(),
          expires_in_s: pos_integer(),
          refresh_token: String.t() | nil
        }

  @doc "The OAuth scope asked for: read-only access to the user's Drive."
  @spec scope() :: String.t()
  def scope, do: @scope

  @doc "The OAuth client from the `.env` file."
  @spec client() :: {:ok, client()} | {:error, String.t()}
  def client do
    case EnvFile.fetch(Paths.env_file(), ["GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET"]) do
      {:ok, %{"GOOGLE_CLIENT_ID" => id, "GOOGLE_CLIENT_SECRET" => secret}} ->
        {:ok, %{id: id, secret: secret}}

      {:error, message} ->
        {:error, "Google client: #{message}"}
    end
  end

  @doc "A new PKCE pair: `{verifier, S256 challenge}`."
  @spec pkce() :: {String.t(), String.t()}
  def pkce do
    verifier = random_string(32)
    {verifier, Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)}
  end

  @doc "A random URL-safe string from `bytes` random bytes, for `state`."
  @spec random_string(pos_integer()) :: String.t()
  def random_string(bytes),
    do: Base.url_encode64(:crypto.strong_rand_bytes(bytes), padding: false)

  @doc """
  The Google sign-in page for the user. Asks for a refresh token
  (`access_type=offline`) and always shows the consent screen, so a new
  refresh token is issued even after an earlier sign-in.
  """
  @spec authorize_url(client(), String.t(), String.t(), String.t()) :: String.t()
  def authorize_url(client, redirect_uri, challenge, state) do
    @auth_url <>
      "?" <>
      URI.encode_query(%{
        "client_id" => client.id,
        "redirect_uri" => redirect_uri,
        "response_type" => "code",
        "scope" => @scope,
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "state" => state,
        "access_type" => "offline",
        "prompt" => "consent"
      })
  end

  @doc "Trades the code from the sign-in redirect for tokens."
  @spec exchange_code(client(), String.t(), String.t(), String.t()) ::
          {:ok, tokens()} | {:error, String.t()}
  def exchange_code(client, code, verifier, redirect_uri) do
    post_token(%{
      "grant_type" => "authorization_code",
      "code" => code,
      "code_verifier" => verifier,
      "redirect_uri" => redirect_uri,
      "client_id" => client.id,
      "client_secret" => client.secret
    })
  end

  @doc "A new access token from a refresh token."
  @spec refresh(client(), String.t()) :: {:ok, tokens()} | {:error, String.t()}
  def refresh(client, refresh_token) do
    post_token(%{
      "grant_type" => "refresh_token",
      "refresh_token" => refresh_token,
      "client_id" => client.id,
      "client_secret" => client.secret
    })
  end

  @doc "Revokes a token at Google. An already invalid token counts as revoked."
  @spec revoke(String.t()) :: :ok | {:error, String.t()}
  def revoke(token) do
    case Http.request(:post, @revoke_url, @form, URI.encode_query(%{"token" => token})) do
      {:ok, status, _headers, _body} when status in [200, 400] ->
        :ok

      {:ok, status, _headers, body} ->
        {:error, "revoking failed (#{status}): #{error_text(body)}"}

      {:error, message} ->
        {:error, "revoking failed: #{message}"}
    end
  end

  defp post_token(form) do
    case Http.request(:post, @token_url, @form, URI.encode_query(form)) do
      {:ok, 200, _headers, body} ->
        parse_tokens(body)

      {:ok, status, _headers, body} ->
        {:error, "Google sign-in failed (#{status}): #{error_text(body)}"}

      {:error, message} ->
        {:error, "Google sign-in failed: #{message}"}
    end
  end

  defp parse_tokens(body) do
    case JSON.decode(body) do
      {:ok, %{"access_token" => access, "expires_in" => expires_in} = json}
      when is_binary(access) and is_integer(expires_in) and expires_in > 0 ->
        {:ok,
         %{access_token: access, expires_in_s: expires_in, refresh_token: json["refresh_token"]}}

      _other ->
        {:error, "Google sign-in failed: unexpected token response"}
    end
  end

  # Google's error responses carry a code and a description, never a token.
  defp error_text(body) do
    case JSON.decode(body) do
      {:ok, %{"error" => error} = json} when is_binary(error) ->
        Enum.join([error | List.wrap(json["error_description"])], ": ")

      _other ->
        "no details"
    end
  end
end
