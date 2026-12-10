defmodule Glimpse.Google.Login do
  @moduledoc """
  Signs the user in to Google Drive, interactively: opens Google's sign-in
  page in the browser, receives the answer on a one-off loopback HTTP server
  (127.0.0.1, a free port), trades the code for tokens (with PKCE) and
  stores the refresh token with `Glimpse.Google.Token`.
  """

  alias Glimpse.Google.{Drive, OAuth, Token}

  @default_timeout_ms 300_000

  @doc """
  Runs the sign-in. Blocks until the user answers in the browser or
  `:timeout_ms` passes (default 5 min). Options: `:open_browser`, a function
  given the sign-in URL (default: macOS `open`); `:timeout_ms`.
  """
  @spec run(keyword()) :: {:ok, %{email: String.t()}} | {:error, String.t()}
  def run(opts \\ []) do
    open_browser = Keyword.get(opts, :open_browser, &open_in_browser/1)
    deadline_ms = now_ms() + Keyword.get(opts, :timeout_ms, @default_timeout_ms)

    with {:ok, client} <- OAuth.client(),
         {:ok, listen} <- listen() do
      try do
        {:ok, port} = :inet.port(listen)
        redirect_uri = "http://127.0.0.1:#{port}"
        {verifier, challenge} = OAuth.pkce()
        state = OAuth.random_string(16)

        with :ok <- open_browser.(OAuth.authorize_url(client, redirect_uri, challenge, state)),
             {:ok, code} <- await_code(listen, state, deadline_ms),
             {:ok, tokens} <- OAuth.exchange_code(client, code, verifier, redirect_uri),
             {:ok, refresh_token} <- refresh_token(tokens),
             :ok <- Token.save_refresh_token(refresh_token),
             {:ok, email} <- Drive.account_email(tokens.access_token) do
          {:ok, %{email: email}}
        end
      after
        :gen_tcp.close(listen)
      end
    end
  end

  defp listen do
    case :gen_tcp.listen(0, [:binary, packet: :http_bin, active: false, ip: {127, 0, 0, 1}]) do
      {:ok, listen} -> {:ok, listen}
      {:error, reason} -> {:error, "cannot listen for the sign-in answer: #{inspect(reason)}"}
    end
  end

  defp open_in_browser(url) do
    case System.cmd("/usr/bin/open", [url], stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {_output, status} -> {:error, "cannot open the browser (open exited #{status})"}
    end
  end

  defp refresh_token(%{refresh_token: token}) when is_binary(token), do: {:ok, token}
  defp refresh_token(_tokens), do: {:error, "Google sent no refresh token; try again"}

  # Serves requests until one carries the sign-in answer. Others (such as a
  # browser's favicon request) get a 404.
  defp await_code(listen, state, deadline_ms) do
    with {:ok, socket} <- accept(listen, deadline_ms) do
      query = read_query(socket, deadline_ms)

      case answer(query, state) do
        :ignore ->
          reply(socket, 404, "")
          await_code(listen, state, deadline_ms)

        {:ok, code} ->
          reply(socket, 200, page("Signed in to Google Drive. You can close this tab."))
          {:ok, code}

        {:error, message} ->
          reply(socket, 400, page("Sign-in failed: #{message}"))
          {:error, message}
      end
    end
  end

  defp accept(listen, deadline_ms) do
    case :gen_tcp.accept(listen, max(deadline_ms - now_ms(), 0)) do
      {:ok, socket} -> {:ok, socket}
      {:error, :timeout} -> {:error, "timed out waiting for the Google sign-in"}
      {:error, reason} -> {:error, "sign-in listener failed: #{inspect(reason)}"}
    end
  end

  defp read_query(socket, deadline_ms) do
    case :gen_tcp.recv(socket, 0, max(deadline_ms - now_ms(), 0)) do
      {:ok, {:http_request, :GET, {:abs_path, path}, _version}} ->
        URI.decode_query(URI.parse(path).query || "")

      _other ->
        %{}
    end
  end

  defp answer(%{"error" => error}, _state), do: {:error, "Google answered #{inspect(error)}"}

  defp answer(%{"code" => code, "state" => state}, state), do: {:ok, code}

  defp answer(%{"code" => _code}, _other_state),
    do: {:error, "the sign-in answer doesn't match this request"}

  defp answer(_query, _state), do: :ignore

  defp reply(socket, status, body) do
    :ok = :inet.setopts(socket, packet: :raw)

    _sent =
      :gen_tcp.send(socket, [
        "HTTP/1.1 #{status} #{if status == 200, do: "OK", else: "Error"}\r\n",
        "content-type: text/html; charset=utf-8\r\n",
        "content-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n",
        body
      ])

    :gen_tcp.close(socket)
  end

  defp page(message),
    do:
      "<!doctype html><title>Glimpse</title>" <>
        "<body style=\"font: 16px -apple-system; margin: 3em\">#{html_escape(message)}</body>"

  defp html_escape(text),
    do:
      text
      |> String.replace("&", "&amp;")
      |> String.replace("<", "&lt;")
      |> String.replace(">", "&gt;")

  defp now_ms, do: System.monotonic_time(:millisecond)
end
