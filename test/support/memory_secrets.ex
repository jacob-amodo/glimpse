defmodule Glimpse.Test.MemorySecrets do
  @moduledoc "`Glimpse.Secrets` store for tests: a map in the `:memory_secrets` application env."

  @behaviour Glimpse.Secrets

  @impl true
  def get(name) do
    case Map.fetch(secrets(), name) do
      {:ok, secret} -> {:ok, secret}
      :error -> :not_found
    end
  end

  @impl true
  def put(name, secret),
    do: Application.put_env(:glimpse, :memory_secrets, Map.put(secrets(), name, secret))

  @impl true
  def delete(name),
    do: Application.put_env(:glimpse, :memory_secrets, Map.delete(secrets(), name))

  defp secrets, do: Application.get_env(:glimpse, :memory_secrets, %{})
end
