defmodule Glimpse.Paths do
  @moduledoc "Where the daemon's socket and the native helpers live."

  @doc """
  Unix socket path. First of: `$GLIMPSE_SOCKET`, the `:socket_path`
  application env, `~/.glimpse/daemon.sock`.
  """
  @spec socket() :: String.t()
  def socket do
    System.get_env("GLIMPSE_SOCKET") ||
      Application.get_env(:glimpse, :socket_path) ||
      Path.expand("~/.glimpse/daemon.sock")
  end

  @doc """
  Absolute path of helper executable `name`: in the `:helper_dir` application
  env if set, else in this app's `priv/native/bin`. Does not check it exists.
  """
  @spec helper(String.t()) :: String.t()
  def helper(name) do
    case Application.get_env(:glimpse, :helper_dir) do
      nil -> Application.app_dir(:glimpse, Path.join("priv/native/bin", name))
      dir -> Path.join(dir, name)
    end
  end
end
