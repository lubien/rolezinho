defmodule Rolezinho.Webhooks.Signature do
  @moduledoc """
  Signs a delivery so the receiver can tell it came from us and wasn't
  replayed later.

  The header is `X-Rolezinho-Signature: t=<unix seconds>,v1=<hex>`, where
  `<hex>` is HMAC-SHA256 over `"<t>.<raw body>"` keyed by the webhook's
  secret. Receivers recompute it over the exact bytes they received and
  reject timestamps that are too old.
  """

  @doc "A fresh webhook secret."
  @spec generate_secret() :: String.t()
  def generate_secret do
    "whsec_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
  end

  @doc "The signature header value for `body`, signed at `timestamp` (unix seconds)."
  @spec header(String.t(), String.t(), integer()) :: String.t()
  def header(secret, body, timestamp) when is_binary(secret) and is_binary(body) do
    "t=#{timestamp},v1=#{sign(secret, body, timestamp)}"
  end

  @doc "The hex HMAC for `body` at `timestamp`."
  @spec sign(String.t(), String.t(), integer()) :: String.t()
  def sign(secret, body, timestamp) do
    :hmac
    |> :crypto.mac(:sha256, secret, "#{timestamp}.#{body}")
    |> Base.encode16(case: :lower)
  end
end
