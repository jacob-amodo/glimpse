defmodule Glimpse.Http do
  @moduledoc """
  HTTP(S) requests through Erlang's `:httpc`, with TLS certificates verified
  against the system's CA store. Tests replace `request/4` with the `:http`
  application env: a function taking the same four arguments.
  """

  @type headers :: [{String.t(), String.t()}]
  @type response :: {:ok, pos_integer(), headers(), binary()} | {:error, String.t()}

  @doc """
  Makes one request and returns the whole response, header names in lower
  case. `body` goes with its `content-type` from `headers`. Redirects are
  followed. Blocks for up to 60 s. Errors name the host, not the URL, as
  query strings can carry secrets.
  """
  @spec request(:get | :post | :head, String.t(), headers(), binary() | nil) :: response()
  def request(method, url, headers, body \\ nil) do
    case Application.get_env(:glimpse, :http) do
      nil -> httpc(method, url, headers, body)
      fake when is_function(fake, 4) -> fake.(method, url, headers, body)
    end
  end

  @doc "Starts the applications `:httpc` needs. Idempotent."
  @spec start() :: :ok
  def start do
    {:ok, _started} = Application.ensure_all_started([:inets, :ssl])
    :ok
  end

  @doc "`:httpc` HTTP options: verified TLS, 10 s to connect, 60 s per request."
  @spec http_options() :: keyword()
  def http_options do
    [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 4,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ],
      connect_timeout: 10_000,
      timeout: 60_000
    ]
  end

  @doc "`headers` as `:httpc` wants them: charlists."
  @spec to_httpc_headers(headers()) :: [{charlist(), charlist()}]
  def to_httpc_headers(headers),
    do: Enum.map(headers, fn {name, value} -> {to_charlist(name), to_charlist(value)} end)

  @doc "Headers from `:httpc` as strings, names in lower case."
  @spec from_httpc_headers([{charlist(), charlist()}]) :: headers()
  def from_httpc_headers(headers),
    do:
      Enum.map(headers, fn {name, value} ->
        {String.downcase(to_string(name)), to_string(value)}
      end)

  defp httpc(method, url, headers, body) do
    :ok = start()
    {content_type, headers} = pop_content_type(headers)
    url = to_charlist(url)

    request =
      if body,
        do: {url, to_httpc_headers(headers), to_charlist(content_type), body},
        else: {url, to_httpc_headers(headers)}

    case :httpc.request(method, request, http_options(), body_format: :binary) do
      {:ok, {{_version, status, _reason}, response_headers, response_body}} ->
        {:ok, status, from_httpc_headers(response_headers), response_body}

      {:error, reason} ->
        {:error, "#{URI.parse(to_string(url)).host}: #{inspect(reason)}"}
    end
  end

  defp pop_content_type(headers) do
    case List.keytake(headers, "content-type", 0) do
      {{_name, type}, rest} -> {type, rest}
      nil -> {"application/octet-stream", headers}
    end
  end
end
