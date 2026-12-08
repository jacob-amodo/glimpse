defmodule Glimpse.Kinds.Web do
  @moduledoc """
  Web glimpse: a borderless window showing a web page or a local file (HTML,
  SVG, PDF...), restyled with custom CSS. Scrolls with the wheel or trackpad;
  clicks drag the window, like every glimpse.

  Parameters:

    * `"url"` (required): an `http`/`https` URL, a `file://` URL or an absolute
      path to an existing file.
    * `"css"`: absolute path to a UTF-8 CSS file to inject.
    * `"style"`: CSS text to inject, after `"css"`, so it wins ties.

  Content sent to the helper: `"url"` (web) or `"file"` (local path), and
  `"css"`, the CSS to inject (`""` for none).
  """

  @behaviour Glimpse

  @keys ~w(url css style)

  @impl true
  def name, do: "web"

  @impl true
  def description,
    do:
      "Shows a web page or local HTML file in a borderless window, restyled with " <>
        "custom CSS (--css FILE, --style TEXT). Use for styled websites, HTML " <>
        "reports, dashboards, documentation pages, SVG or PDF files."

  @impl true
  def tags,
    do:
      ~w(web website page site url link html css stylesheet styled browser dashboard report svg pdf)

  @impl true
  def helper, do: "web-glimpse"

  @impl true
  def cli_args, do: [{"url", :url}]

  @impl true
  def cli_switches, do: [css: :path, style: :string]

  @impl true
  def validate(%{"url" => url} = params) when is_binary(url) do
    with :ok <- no_extra_keys(params),
         {:ok, target} <- target(url),
         {:ok, file_css} <- css_file(Map.get(params, "css")),
         {:ok, style} <- style(Map.get(params, "style")) do
      css = [file_css, style] |> Enum.reject(&(&1 == "")) |> Enum.join("\n")
      {:ok, Map.put(target, "css", css)}
    end
  end

  def validate(_params),
    do: {:error, "web: url is required (an http(s) URL or an absolute file path)"}

  defp no_extra_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "web: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end

  defp target("file://" <> encoded), do: local_file(URI.decode(encoded))

  defp target(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and host not in [nil, ""] ->
        {:ok, %{"url" => url}}

      %URI{scheme: nil} ->
        local_file(url)

      _other ->
        {:error, "web: url must be an http(s) URL or a file path, got #{inspect(url)}"}
    end
  end

  defp local_file(path) do
    with :ok <- absolute("url", path),
         :ok <- regular_file(path) do
      {:ok, %{"file" => path}}
    end
  end

  defp css_file(nil), do: {:ok, ""}

  defp css_file(path) when is_binary(path) do
    with :ok <- absolute("css", path),
         :ok <- regular_file(path),
         {:ok, css} <- File.read(path) do
      if String.valid?(css), do: {:ok, css}, else: {:error, "web: css is not UTF-8 text: #{path}"}
    end
  end

  defp css_file(_other), do: {:error, "web: css must be a file path"}

  defp style(nil), do: {:ok, ""}
  defp style(text) when is_binary(text), do: {:ok, text}
  defp style(_other), do: {:error, "web: style must be CSS text"}

  defp absolute(param, path) do
    if Path.type(path) == :absolute,
      do: :ok,
      else: {:error, "web: #{param} path must be absolute, got #{path}"}
  end

  defp regular_file(path) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular}} -> :ok
      {:ok, _stat} -> {:error, "web: not a regular file: #{path}"}
      {:error, reason} -> {:error, "web: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end
end
