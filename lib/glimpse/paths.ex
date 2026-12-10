defmodule Glimpse.Paths do
  @moduledoc "Where the daemon's socket, the native helpers and external tools live."

  # launchd gives the daemon a minimal PATH, so look in the usual install
  # folders too.
  @tool_dirs ["~/.local/bin", "/usr/local/bin"]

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

  @doc """
  The `.env` file holding the Google OAuth client (`GOOGLE_CLIENT_ID`,
  `GOOGLE_CLIENT_SECRET`). First of: `$GLIMPSE_ENV_FILE` (the CLI wrapper and
  the LaunchAgent set it to the repo's `.env`), the `:env_file` application
  env, `~/.glimpse/.env`.
  """
  @spec env_file() :: String.t()
  def env_file do
    System.get_env("GLIMPSE_ENV_FILE") ||
      Application.get_env(:glimpse, :env_file) ||
      Path.expand("~/.glimpse/.env")
  end

  @doc """
  Folder for images downloaded from Google Drive: the `:drive_cache_dir`
  application env, else `glimpse-drive` in the system temporary folder,
  which macOS clears of old files.
  """
  @spec drive_cache_dir() :: String.t()
  def drive_cache_dir do
    Application.get_env(:glimpse, :drive_cache_dir) ||
      Path.join(System.tmp_dir!(), "glimpse-drive")
  end

  @doc """
  Absolute path of the executable tool `name` (`"ffmpeg"` for RTSP video,
  `"yt-dlp"` for YouTube), or `nil`. A path set for it in the `:executables`
  application env (`%{"ffmpeg" => "/path"}`) is the only candidate; otherwise
  the first found in `PATH`, `~/.local/bin`, `/usr/local/bin`.
  """
  @spec executable(String.t()) :: String.t() | nil
  def executable(name) do
    candidates =
      case Map.fetch(Application.get_env(:glimpse, :executables, %{}), name) do
        {:ok, path} -> [path]
        :error -> [System.find_executable(name) | Enum.map(@tool_dirs, &Path.expand(name, &1))]
      end

    Enum.find(candidates, &executable?/1)
  end

  defp executable?(nil), do: false

  defp executable?(path) do
    match?(
      {:ok, %File.Stat{type: :regular, mode: mode}} when Bitwise.band(mode, 0o111) != 0,
      File.stat(path)
    )
  end
end
