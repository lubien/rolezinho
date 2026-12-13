defmodule Rolezinho.Webhooks.UrlGuardTest do
  use ExUnit.Case, async: true

  alias Rolezinho.Webhooks.UrlGuard

  describe "validate/1" do
    test "accepts a public https URL" do
      assert UrlGuard.validate("https://hooks.example.com/abc?x=1") == :ok
      assert UrlGuard.validate("https://8.8.8.8:8443/hook") == :ok
    end

    test "rejects anything that isn't https" do
      assert {:error, _} = UrlGuard.validate("http://hooks.example.com")
      assert {:error, _} = UrlGuard.validate("ftp://hooks.example.com")
      assert {:error, _} = UrlGuard.validate("javascript:alert(1)")
      assert {:error, _} = UrlGuard.validate("not a url")
    end

    test "rejects userinfo and a missing host" do
      assert {:error, _} = UrlGuard.validate("https://user:pass@hooks.example.com")
      assert {:error, _} = UrlGuard.validate("https:///path")
    end

    test "rejects localhost and literal private addresses" do
      for url <- [
            "https://localhost/x",
            "https://api.localhost/x",
            "https://127.0.0.1/x",
            "https://10.0.0.5/x",
            "https://169.254.169.254/latest/meta-data",
            "https://[::1]/x",
            "https://[fdaa::3]/x"
          ] do
        assert {:error, "must point to a public address"} = UrlGuard.validate(url), url
      end
    end
  end

  describe "public_ip?/1" do
    test "blocks private, loopback, link-local, CGNAT, and reserved IPv4" do
      for ip <- [
            {0, 0, 0, 0},
            {10, 1, 2, 3},
            {100, 64, 0, 1},
            {127, 0, 0, 1},
            {169, 254, 169, 254},
            {172, 16, 0, 1},
            {172, 31, 255, 255},
            {192, 168, 1, 1},
            {224, 0, 0, 1},
            {255, 255, 255, 255}
          ] do
        refute UrlGuard.public_ip?(ip), inspect(ip)
      end
    end

    test "blocks loopback, unique-local (Fly 6PN), link-local, and IPv4-mapped private IPv6" do
      for ip <- [
            {0, 0, 0, 0, 0, 0, 0, 1},
            {0xFDAA, 0, 0, 0, 0, 0, 0, 2},
            {0xFE80, 0, 0, 0, 0, 0, 0, 1},
            {0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 1},
            {0x64, 0xFF9B, 0, 0, 0, 0, 0x0A00, 1}
          ] do
        refute UrlGuard.public_ip?(ip), inspect(ip)
      end
    end

    test "allows public addresses" do
      assert UrlGuard.public_ip?({8, 8, 8, 8})
      assert UrlGuard.public_ip?({172, 32, 0, 1})
      assert UrlGuard.public_ip?({0x2606, 0x4700, 0, 0, 0, 0, 0, 0x1111})
      assert UrlGuard.public_ip?({0, 0, 0, 0, 0, 0xFFFF, 0x0808, 0x0808})
    end
  end

  describe "resolve/1" do
    test "returns a literal public address as-is" do
      assert UrlGuard.resolve("8.8.8.8") == {:ok, {8, 8, 8, 8}}
    end

    test "refuses names and literals that land on internal addresses" do
      assert UrlGuard.resolve("127.0.0.1") == {:error, :blocked_address}
      assert UrlGuard.resolve("[::1]") == {:error, :blocked_address}
      assert UrlGuard.resolve("localhost") == {:error, :blocked_address}
    end

    test "reports a name that doesn't resolve" do
      assert UrlGuard.resolve("does-not-exist.invalid") == {:error, :unresolvable}
    end
  end
end
