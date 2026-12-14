defmodule Glimpse.Kinds.Vim do
  @moduledoc """
  Vim glimpse: Neovim itself in a borderless window, editing a file. The user
  types in it as in any terminal; Claude drives it with actions, or with
  Neovim's own remote API on the window's socket.

  The helper runs `nvim --embed --listen SOCKET FILE` (with the user's own
  config) and draws Neovim's screen itself (its UI protocol, with line
  grids), on the dark panel other text glimpses use. Quitting Neovim (`:q`)
  closes the window.

  Parameters (string keys):

    * `"file"` (required): absolute path of a file to edit, or of a
      directory. A file that doesn't exist yet is created on `:w`; its folder
      must exist.
    * `"line"`: line to open at (from 1).
    * `"font_size"`: points, 9 to 32; default 13.

  Content sent to the helper: `"nvim"` (the executable), `"file"`, `"line"`
  (or nil), `"font_size"` and `"socket"`, a fresh Unix socket path that
  Neovim listens on.

  ## Actions

  Every action's result includes `"socket"`. Read anything with
  `nvim --server SOCKET --remote-expr EXPR`, for example
  `join(getline(1, '$'), "\\n")` for the whole buffer.

    * `keys TEXT`: `{"cmd": "keys", "keys": TEXT}`; types TEXT as if the user
      had (Vim key notation: `<Esc>`, `<CR>`, `<C-w>`).
    * `cmd EXCMD`: `{"cmd": "command", "command": EXCMD}`; runs an Ex command
      (`w`, `%s/a/b/g`, `set number`).
    * `goto --line N`: jumps to line N and centres it.
    * `edit FILE`: opens another file in the window.
  """

  @behaviour Glimpse

  alias Glimpse.Paths

  @keys ~w(file line font_size)
  @default_font_size 13

  @impl true
  def name, do: "vim"

  @impl true
  def description,
    do:
      "Neovim in a borderless window, editing a file with the user's own config; the user " <>
        "types in it and Claude can drive it (keys, Ex commands, jump to a line, read the " <>
        "buffer). Use to show or edit code or text together."

  @impl true
  def tags,
    do:
      ~w(vim nvim neovim editor edit code source file text terminal console buffer config script)

  @impl true
  def helper, do: "vim-glimpse"

  @impl true
  def cli_args, do: [{"file", :path}]

  @impl true
  def cli_switches, do: [line: :integer, font_size: :float]

  @impl true
  def actions,
    do: [
      {"keys", [{"keys", :string}], []},
      {"cmd", [{"command", :string}], []},
      {"goto", [], [line: :integer]},
      {"edit", [{"file", :path}], []}
    ]

  @impl true
  def validate(%{"file" => file} = params) when is_binary(file) do
    with :ok <- only_keys(params, @keys),
         :ok <- editable(file),
         {:ok, line} <- line(Map.get(params, "line")),
         {:ok, size} <- font_size(Map.get(params, "font_size", @default_font_size)),
         {:ok, nvim} <- nvim() do
      {:ok,
       %{
         "nvim" => nvim,
         "file" => file,
         "line" => line,
         "font_size" => size,
         "socket" => socket()
       }}
    end
  end

  def validate(_params), do: {:error, "vim: file is required (a file or folder to edit)"}

  @impl true
  def act("keys", %{"keys" => keys} = params, content) when is_binary(keys) and keys != "" do
    with :ok <- only_keys(params, ["keys"]) do
      {:ok, %{"cmd" => "keys", "keys" => keys}, result(content, %{"sent" => keys})}
    end
  end

  def act("keys", _params, _content), do: {:error, "vim: keys needs the keys to type"}

  def act("cmd", %{"command" => command} = params, content)
      when is_binary(command) and command != "" do
    with :ok <- only_keys(params, ["command"]) do
      {:ok, %{"cmd" => "command", "command" => command}, result(content, %{"ran" => command})}
    end
  end

  def act("cmd", _params, _content), do: {:error, "vim: cmd needs an Ex command"}

  def act("goto", %{"line" => n} = params, content) when is_integer(n) and n >= 1 do
    with :ok <- only_keys(params, ["line"]) do
      {:ok, %{"cmd" => "command", "command" => "normal! #{n}Gzz"},
       result(content, %{"line" => n})}
    end
  end

  def act("goto", _params, _content), do: {:error, "vim: goto needs --line N (from 1)"}

  def act("edit", %{"file" => file} = params, content) when is_binary(file) do
    with :ok <- only_keys(params, ["file"]),
         :ok <- editable(file) do
      {:ok, %{"cmd" => "command", "command" => "edit " <> escape(file)},
       result(content, %{"editing" => file})}
    end
  end

  def act("edit", _params, _content), do: {:error, "vim: edit needs a file"}

  def act(action, _params, _content), do: {:error, "vim: unknown action #{inspect(action)}"}

  @doc """
  A path escaped for an Ex command line, as Vim's `fnameescape()` does.

      iex> Glimpse.Kinds.Vim.escape("/tmp/my notes #1.md")
      "/tmp/my\\\\ notes\\\\ \\\\#1.md"
  """
  @spec escape(String.t()) :: String.t()
  def escape(path), do: String.replace(path, ~r/[ \t\n*?\[{`$\\%#'"|!<]/, "\\\\\\0")

  defp result(%{"socket" => socket}, fields), do: Map.put(fields, "socket", socket)

  defp editable(path) do
    cond do
      Path.type(path) != :absolute -> {:error, "vim: file must be an absolute path, got #{path}"}
      File.exists?(path) -> :ok
      File.dir?(Path.dirname(path)) -> :ok
      true -> {:error, "vim: no such folder #{Path.dirname(path)}"}
    end
  end

  defp line(nil), do: {:ok, nil}
  defp line(n) when is_integer(n) and n >= 1, do: {:ok, n}
  defp line(n), do: {:error, "vim: line must be a whole number from 1, got #{inspect(n)}"}

  defp font_size(size) when is_number(size) and size >= 9 and size <= 32, do: {:ok, size}

  defp font_size(size),
    do: {:error, "vim: font_size must be 9 to 32 points, got #{inspect(size)}"}

  defp nvim do
    case Paths.executable("nvim") do
      nil ->
        {:error, "vim: needs Neovim (nvim), not found in PATH, ~/.local/bin or /usr/local/bin"}

      path ->
        {:ok, path}
    end
  end

  # Unix socket paths are limited to about 100 bytes, so keep it short.
  defp socket,
    do: Path.join(System.tmp_dir!(), "glimpse-nvim-#{System.unique_integer([:positive])}.sock")

  defp only_keys(params, allowed) do
    case Map.keys(params) -- allowed do
      [] -> :ok
      extra -> {:error, "vim: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end
end
