defmodule Glimpse.Secrets do
  @moduledoc """
  Small secrets kept between runs, such as the Google refresh token. The store
  is the `:secrets` application env, a module implementing this behaviour;
  `Glimpse.Secrets.Keychain` (the login Keychain) by default.
  """

  @doc "The secret stored under `name`."
  @callback get(name :: String.t()) :: {:ok, String.t()} | :not_found | {:error, String.t()}

  @doc "Stores `secret` under `name`, replacing any earlier one."
  @callback put(name :: String.t(), secret :: String.t()) :: :ok | {:error, String.t()}

  @doc "Removes the secret under `name`; `:ok` if there was none."
  @callback delete(name :: String.t()) :: :ok | {:error, String.t()}

  @spec get(String.t()) :: {:ok, String.t()} | :not_found | {:error, String.t()}
  def get(name), do: store().get(name)

  @spec put(String.t(), String.t()) :: :ok | {:error, String.t()}
  def put(name, secret), do: store().put(name, secret)

  @spec delete(String.t()) :: :ok | {:error, String.t()}
  def delete(name), do: store().delete(name)

  defp store, do: Application.get_env(:glimpse, :secrets, Glimpse.Secrets.Keychain)
end
