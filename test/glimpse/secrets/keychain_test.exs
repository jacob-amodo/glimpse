defmodule Glimpse.Secrets.KeychainTest do
  # Uses the real login Keychain; run with `mix test --only keychain`.
  use ExUnit.Case

  alias Glimpse.Secrets.Keychain

  @moduletag :keychain

  test "stores, reads, replaces and deletes a secret" do
    name = "test-#{System.unique_integer([:positive])}"
    on_exit(fn -> Keychain.delete(name) end)

    assert Keychain.get(name) == :not_found
    assert :ok = Keychain.put(name, "1//first-secret.value")
    assert Keychain.get(name) == {:ok, "1//first-secret.value"}
    assert :ok = Keychain.put(name, "second")
    assert Keychain.get(name) == {:ok, "second"}
    assert :ok = Keychain.delete(name)
    assert Keychain.get(name) == :not_found
    assert :ok = Keychain.delete(name)
  end

  test "refuses characters it can't pass safely" do
    assert {:error, _message} = Keychain.put("test-bad", "has space")
    assert {:error, _message} = Keychain.put("test-bad", "semi;colon")
  end
end
