defmodule RolezinhoWeb.Plugs.ClientIp do
  @moduledoc """
  Sets `conn.remote_ip` to the visitor's address when the app runs behind
  Fly's proxy, so everything downstream (rate limiters, logs) can read
  `conn.remote_ip` and never parse headers on its own.

  Behind Fly, the socket peer is the proxy. The visitor's address arrives in
  `Fly-Client-IP`, which the proxy **replaces** with what it saw, whatever the
  client sent. `X-Forwarded-For` is not used: the proxy keeps any entries the
  client sent and appends after them, so its first entry is whatever the
  client chose.

  Without the header (dev, tests) or with a value that is not an IP address,
  `conn.remote_ip` stays the socket peer.
  """

  @behaviour Plug

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    with [value | _] <- Plug.Conn.get_req_header(conn, "fly-client-ip"),
         {:ok, ip} <-
           value |> String.trim() |> String.to_charlist() |> :inet.parse_strict_address() do
      %{conn | remote_ip: ip}
    else
      _no_header_or_not_an_ip -> conn
    end
  end
end
