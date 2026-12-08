defmodule ClaudeDisplay.Paths do
  @moduledoc "Where the daemon's socket and the native helpers live."

  @doc """
  Unix socket path. First of: `$CLAUDE_DISPLAY_SOCKET`, the `:socket_path`
  application env, `~/.claude-display/daemon.sock`.
  """
  @spec socket() :: String.t()
  def socket, do: raise("not implemented")

  @doc """
  Absolute path of helper executable `name`: in the `:helper_dir` application
  env if set, else in this app's `priv/native/bin`. Does not check it exists.
  """
  @spec helper(String.t()) :: String.t()
  def helper(_name), do: raise("not implemented")
end
