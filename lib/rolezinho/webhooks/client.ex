defmodule Rolezinho.Webhooks.Client do
  @moduledoc """
  Sends one signed POST to a webhook URL. The implementation is chosen by
  config (`:rolezinho, :webhook_client`): `Rolezinho.Webhooks.HTTPClient`
  in dev and prod, an in-memory one in tests.

  Implementations must run the URL through `Rolezinho.Webhooks.UrlGuard`
  before connecting. Errors are short atoms that are safe to show the
  owner: never an internal address or a response body.
  """

  @type error ::
          :blocked_address
          | :unresolvable
          | :invalid_url
          | :timeout
          | :connection_refused
          | :tls_error
          | :connection_failed

  @doc "Returns the response's HTTP status, or why no response came back."
  @callback post(url :: String.t(), body :: String.t(), headers :: [{String.t(), String.t()}]) ::
              {:ok, non_neg_integer()} | {:error, error()}

  @doc "The configured implementation."
  @spec impl() :: module()
  def impl, do: Application.fetch_env!(:rolezinho, :webhook_client)
end
