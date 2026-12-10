defmodule Glimpse.Google.Drive do
  @moduledoc """
  The Google Drive API (v3), read-only, as the signed-in user: Drive links to
  file ids, file metadata, downloads. Shared drives are included. The API
  base URL is the `:drive_api_base` application env (tests point it at a
  local server), `https://www.googleapis.com` by default.
  """

  alias Glimpse.Google.Token
  alias Glimpse.{Http, Paths}

  @hosts ~w(drive.google.com docs.google.com)
  @file_id ~r/\A[A-Za-z0-9_-]{10,}\z/
  @extensions %{
    "image/png" => ".png",
    "image/jpeg" => ".jpg",
    "image/gif" => ".gif",
    "image/tiff" => ".tiff",
    "image/bmp" => ".bmp",
    "image/heic" => ".heic",
    "image/heif" => ".heic",
    "image/webp" => ".webp"
  }

  @type metadata :: %{
          name: String.t(),
          mime_type: String.t(),
          size_B: non_neg_integer() | nil,
          can_download: boolean()
        }

  @doc """
  The file id in a Drive link: `drive.google.com/file/d/ID/...` (also with
  `/u/N/`), `drive.google.com/open?id=ID`, `drive.google.com/uc?id=ID`,
  `docs.google.com/file/d/ID`. `:error` for anything else.
  """
  @spec file_id(String.t()) :: {:ok, String.t()} | :error
  def file_id(source) do
    uri = URI.parse(source)

    with true <- uri.scheme in ["http", "https"] and uri.host in @hosts,
         id when is_binary(id) <- id_in(uri),
         true <- id =~ @file_id do
      {:ok, id}
    else
      _not_a_drive_link -> :error
    end
  end

  defp id_in(uri) do
    case String.split(uri.path || "", "/", trim: true) do
      ["file", "d", id | _rest] -> id
      ["file", "u", _account, "d", id | _rest] -> id
      [page] when page in ["open", "uc"] -> URI.decode_query(uri.query || "")["id"]
      _other -> nil
    end
  end

  @doc "The file's name, MIME type, size and whether the user may download it."
  @spec metadata(String.t()) :: {:ok, metadata()} | {:error, String.t()}
  def metadata(id) do
    query = %{
      "fields" => "name,mimeType,size,capabilities/canDownload",
      "supportsAllDrives" => "true"
    }

    with {:ok, body} <- get(id, "#{api_base()}/drive/v3/files/#{id}?#{URI.encode_query(query)}"),
         {:ok, %{"name" => name, "mimeType" => type} = json} <- JSON.decode(body) do
      {:ok,
       %{
         name: name,
         mime_type: type,
         size_B: json["size"] && String.to_integer(json["size"]),
         can_download: get_in(json, ["capabilities", "canDownload"]) != false
       }}
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _other -> {:error, "Google Drive: unexpected metadata for #{id}"}
    end
  end

  @doc """
  Checks the file can be shown as `kind` (`"image"` or `"video"`): its MIME
  type is `kind/*` and the user may download it. Returns its metadata.
  """
  @spec check_media(String.t(), String.t()) :: {:ok, metadata()} | {:error, String.t()}
  def check_media(id, kind) do
    with {:ok, meta} <- metadata(id) do
      cond do
        not String.starts_with?(meta.mime_type, kind <> "/") ->
          {:error, "Google Drive file #{inspect(meta.name)} is #{meta.mime_type}, not a #{kind}"}

        not meta.can_download ->
          {:error,
           "the owner of Google Drive file #{inspect(meta.name)} has turned off downloads"}

        true ->
          {:ok, meta}
      end
    end
  end

  @doc """
  Downloads an image file to `Glimpse.Paths.drive_cache_dir/0` and returns
  its path, named by file id with an extension for its type. Blocks until
  the whole file is downloaded.
  """
  @spec download_image(String.t()) :: {:ok, Path.t()} | {:error, String.t()}
  def download_image(id) do
    with {:ok, meta} <- check_media(id, "image"),
         {:ok, body} <- get(id, media_url(id)) do
      dir = Paths.drive_cache_dir()
      path = Path.join(dir, id <> extension(meta))

      with :ok <- File.mkdir_p(dir), :ok <- File.write(path, body) do
        {:ok, path}
      else
        {:error, reason} -> {:error, "cannot save #{path}: #{:file.format_error(reason)}"}
      end
    end
  end

  @doc "The API URL of the file's content. Needs an `Authorization` header."
  @spec media_url(String.t()) :: String.t()
  def media_url(id), do: "#{api_base()}/drive/v3/files/#{id}?alt=media&supportsAllDrives=true"

  @doc "The email address of the account `access_token` belongs to."
  @spec account_email(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def account_email(access_token) do
    url = "#{api_base()}/drive/v3/about?fields=user(emailAddress)"

    with {:ok, body} <- get_with(access_token, "your account", url),
         {:ok, %{"user" => %{"emailAddress" => email}}} <- JSON.decode(body) do
      {:ok, email}
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _other -> {:error, "Google Drive: unexpected account details"}
    end
  end

  @doc "The Drive API base URL."
  @spec api_base() :: String.t()
  def api_base, do: Application.get_env(:glimpse, :drive_api_base, "https://www.googleapis.com")

  defp get(id, url) do
    with {:ok, token} <- Token.access_token(), do: get_with(token, id, url)
  end

  defp get_with(token, what, url) do
    case Http.request(:get, url, [{"authorization", "Bearer " <> token}]) do
      {:ok, 200, _headers, body} ->
        {:ok, body}

      {:ok, 404, _headers, _body} ->
        {:error, "Google Drive: no file #{what}, or you can't see it"}

      {:ok, status, _headers, body} ->
        {:error, "Google Drive: #{status} #{error_text(body)}"}

      {:error, message} ->
        {:error, "Google Drive: #{message}"}
    end
  end

  defp error_text(body) do
    case JSON.decode(body) do
      {:ok, %{"error" => %{"message" => message}}} when is_binary(message) -> message
      _other -> "error"
    end
  end

  defp extension(%{name: name, mime_type: type}) do
    case Path.extname(name) do
      "" -> Map.get(@extensions, type, "")
      extension -> String.downcase(extension)
    end
  end
end
