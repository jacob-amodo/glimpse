defmodule Glimpse.Google.Token do
  @moduledoc """
  Access tokens for the Drive API, made from the refresh token kept in
  `Glimpse.Secrets`. In the daemon this GenServer caches each access token
  until a minute before it expires; without it (the CLI) every call asks
  Google for a new one.

  Signing out from the CLI deletes the refresh token, but a daemon keeps a
  cached access token until it expires (at most an hour).
  """

  use GenServer

  alias Glimpse.Google.OAuth
  alias Glimpse.Secrets

  @secret_name "google-refresh-token"
  @margin_ms 60_000
  @not_signed_in "not signed in to Google Drive; run `glimpse drive login`"

  @doc false
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "A valid access token. May block while Google is asked for one (up to 60 s)."
  @spec access_token() :: {:ok, String.t()} | {:error, String.t()}
  def access_token do
    if Process.whereis(__MODULE__) do
      GenServer.call(__MODULE__, :access_token, 70_000)
    else
      with {:ok, token, _expires_at_ms} <- fetch(), do: {:ok, token}
    end
  end

  @doc "Whether a refresh token is stored. Says nothing about whether it still works."
  @spec signed_in?() :: boolean()
  def signed_in?, do: match?({:ok, _token}, Secrets.get(@secret_name))

  @doc "Stores the refresh token from a new sign-in and drops any cached access token."
  @spec save_refresh_token(String.t()) :: :ok | {:error, String.t()}
  def save_refresh_token(refresh_token) do
    with :ok <- Secrets.put(@secret_name, refresh_token), do: clear_cache()
  end

  @doc "Signs out: revokes the refresh token at Google (best effort) and deletes it."
  @spec forget() :: :ok | {:error, String.t()}
  def forget do
    with {:ok, refresh_token} <- Secrets.get(@secret_name) do
      _revoked_or_not = OAuth.revoke(refresh_token)
    end

    with :ok <- Secrets.delete(@secret_name), do: clear_cache()
  end

  defp clear_cache do
    if Process.whereis(__MODULE__), do: GenServer.cast(__MODULE__, :clear)
    :ok
  end

  defp fetch do
    with {:ok, refresh_token} <- refresh_token(),
         {:ok, client} <- OAuth.client(),
         {:ok, tokens} <- refresh(client, refresh_token) do
      {:ok, tokens.access_token, now_ms() + tokens.expires_in_s * 1000}
    end
  end

  defp refresh_token do
    case Secrets.get(@secret_name) do
      {:ok, token} -> {:ok, token}
      :not_found -> {:error, @not_signed_in}
      {:error, message} -> {:error, message}
    end
  end

  defp refresh(client, refresh_token) do
    case OAuth.refresh(client, refresh_token) do
      {:ok, tokens} -> {:ok, tokens}
      {:error, message} -> {:error, "#{message}; run `glimpse drive login` to sign in again"}
    end
  end

  defp now_ms, do: System.monotonic_time(:millisecond)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call(:access_token, _from, {token, expires_at_ms} = cached) do
    if now_ms() < expires_at_ms - @margin_ms,
      do: {:reply, {:ok, token}, cached},
      else: handle_call(:access_token, nil, nil)
  end

  def handle_call(:access_token, _from, nil) do
    case fetch() do
      {:ok, token, expires_at_ms} -> {:reply, {:ok, token}, {token, expires_at_ms}}
      {:error, message} -> {:reply, {:error, message}, nil}
    end
  end

  @impl true
  def handle_cast(:clear, _cached), do: {:noreply, nil}
end
