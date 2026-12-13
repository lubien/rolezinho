defmodule Rolezinho.Webhooks.HTTPClient do
  @moduledoc """
  The real `Rolezinho.Webhooks.Client`, on Req.

  The host is resolved and checked by `Rolezinho.Webhooks.UrlGuard`, and
  the request goes to that resolved address while TLS (SNI and certificate
  verification) and the `Host` header keep the original hostname, via
  Mint's `:hostname` connect option. Connecting by name instead would
  resolve DNS a second time, which is the gap a DNS-rebinding attack uses.

  Redirects are not followed (a redirect is a second, unchecked URL), Req's
  own retries are off (Oban retries), and the response body is never read:
  only the status matters, and an endpoint shouldn't be able to make us
  download anything.
  """
  @behaviour Rolezinho.Webhooks.Client

  alias Rolezinho.Webhooks.UrlGuard

  defp timeout_ms, do: 5_000

  @impl true
  def post(url, body, headers) do
    with :ok <- valid_url(url),
         %URI{host: host} = uri = URI.parse(url),
         {:ok, address} <- UrlGuard.resolve(host) do
      request(uri, address, body, headers)
    end
  end

  defp valid_url(url) do
    case UrlGuard.validate(url) do
      :ok -> :ok
      {:error, _message} -> {:error, :invalid_url}
    end
  end

  defp request(%URI{host: host} = uri, address, body, headers) do
    pinned_url = URI.to_string(%URI{uri | host: address |> :inet.ntoa() |> to_string()})

    [
      method: :post,
      url: pinned_url,
      body: body,
      headers: headers,
      connect_options: [hostname: host, timeout: timeout_ms()],
      inet6: tuple_size(address) == 8,
      receive_timeout: timeout_ms(),
      redirect: false,
      retry: false,
      decode_body: false,
      into: fn {:data, _chunk}, acc -> {:halt, acc} end
    ]
    |> Req.new()
    |> Req.request()
    |> case do
      {:ok, %Req.Response{status: status}} -> {:ok, status}
      {:error, exception} -> {:error, classify(exception)}
    end
  end

  defp classify(%Req.TransportError{reason: :timeout}), do: :timeout
  defp classify(%Req.TransportError{reason: :econnrefused}), do: :connection_refused
  defp classify(%Req.TransportError{reason: {:tls_alert, _alert}}), do: :tls_error
  defp classify(%Req.TransportError{reason: {:bad_certificate, _detail}}), do: :tls_error
  defp classify(_exception), do: :connection_failed
end
