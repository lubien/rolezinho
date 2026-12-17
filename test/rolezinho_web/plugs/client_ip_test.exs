defmodule RolezinhoWeb.Plugs.ClientIpTest do
  use ExUnit.Case, async: true

  import Plug.Test

  alias RolezinhoWeb.Plugs.ClientIp

  defp call(headers) do
    headers
    |> Enum.reduce(conn(:get, "/"), fn {name, value}, conn ->
      Plug.Conn.put_req_header(conn, name, value)
    end)
    |> ClientIp.call(ClientIp.init([]))
  end

  describe "call/2" do
    test "takes the visitor's address from Fly-Client-IP" do
      assert call([{"fly-client-ip", "203.0.113.9"}]).remote_ip == {203, 0, 113, 9}
    end

    test "accepts IPv6" do
      assert call([{"fly-client-ip", "2001:db8::1"}]).remote_ip ==
               {0x2001, 0xDB8, 0, 0, 0, 0, 0, 1}
    end

    test "never reads X-Forwarded-For, whose first entry the client controls" do
      conn = call([{"x-forwarded-for", "6.6.6.6, 203.0.113.9"}])
      assert conn.remote_ip == {127, 0, 0, 1}
    end

    test "keeps the socket peer when the header is missing or not an IP" do
      assert call([]).remote_ip == {127, 0, 0, 1}
      assert call([{"fly-client-ip", "not-an-ip"}]).remote_ip == {127, 0, 0, 1}
      assert call([{"fly-client-ip", "1.2.3.4, 5.6.7.8"}]).remote_ip == {127, 0, 0, 1}
    end
  end
end
