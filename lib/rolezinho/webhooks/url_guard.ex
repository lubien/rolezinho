defmodule Rolezinho.Webhooks.UrlGuard do
  @moduledoc """
  Keeps webhook delivery from becoming server-side request forgery.

  A webhook URL is chosen by a user and our server POSTs to it, so without
  a guard anyone could make the server call `localhost`, the cloud metadata
  service, or — on Fly.io — every app on the organization's private
  network (`fdaa::/16`). Two checks, at two moments:

    * `validate/1`, when the URL is saved: `https` only, a host, no
      userinfo, and not a literal private address. This is feedback for
      the form, not the protection.
    * `resolve/1`, when a request is about to go out: resolves the host and
      returns one address to connect to, refusing if **any** resolved
      address is non-public. The caller must connect to that exact address
      (`Rolezinho.Webhooks.HTTPClient` does), so a DNS answer that changes
      between the check and the connection (DNS rebinding) cannot reach an
      internal address.
  """

  import Bitwise

  @type address :: :inet.ip_address()

  @doc "Checks a URL's shape. Returns `:ok` or `{:error, message}`."
  @spec validate(String.t()) :: :ok | {:error, String.t()}
  def validate(url) when is_binary(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host, userinfo: nil}}
      when is_binary(host) and host != "" ->
        validate_host(host)

      {:ok, %URI{scheme: "https", userinfo: userinfo}} when is_binary(userinfo) ->
        {:error, "can't include a username or password"}

      {:ok, %URI{scheme: "https"}} ->
        {:error, "must include a host"}

      {:ok, %URI{}} ->
        {:error, "must start with https://"}

      {:error, _part} ->
        {:error, "is not a valid URL"}
    end
  end

  defp validate_host(host) do
    if public_host?(host), do: :ok, else: {:error, "must point to a public address"}
  end

  defp public_host?(host) do
    case parse_ip(host) do
      {:ok, address} -> public_ip?(address)
      :error -> not localhost?(String.downcase(host))
    end
  end

  defp localhost?(host), do: host == "localhost" or String.ends_with?(host, ".localhost")

  @doc """
  Resolves `host` to a single public address to connect to.

  Returns `{:error, :blocked_address}` when any resolved address is private,
  loopback, link-local, or otherwise reserved, and `{:error, :unresolvable}`
  when the name doesn't resolve.
  """
  @spec resolve(String.t()) :: {:ok, address()} | {:error, :blocked_address | :unresolvable}
  def resolve(host) when is_binary(host) do
    case lookup(host) do
      [] ->
        {:error, :unresolvable}

      [first | _] = addresses ->
        if Enum.all?(addresses, &public_ip?/1), do: {:ok, first}, else: {:error, :blocked_address}
    end
  end

  defp lookup(host) do
    case parse_ip(host) do
      {:ok, address} ->
        [address]

      :error ->
        charlist = String.to_charlist(host)
        lookup_family(charlist, :inet) ++ lookup_family(charlist, :inet6)
    end
  end

  defp lookup_family(charlist, family) do
    case :inet.getaddrs(charlist, family) do
      {:ok, addresses} -> addresses
      {:error, _reason} -> []
    end
  end

  defp parse_ip(host) do
    host
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
    |> String.to_charlist()
    |> :inet.parse_strict_address()
    |> case do
      {:ok, address} -> {:ok, address}
      {:error, _reason} -> :error
    end
  end

  @doc "Whether an address is publicly routable (not private or reserved)."
  @spec public_ip?(address()) :: boolean()
  def public_ip?({_, _, _, _} = address) do
    value = ipv4_to_integer(address)
    not Enum.any?(blocked_ipv4(), fn {network, bits} -> in_network?(value, network, bits, 32) end)
  end

  def public_ip?({0, 0, 0, 0, 0, 0xFFFF, high, low}), do: public_ip?(embedded_ipv4(high, low))
  def public_ip?({0x64, 0xFF9B, 0, 0, 0, 0, high, low}), do: public_ip?(embedded_ipv4(high, low))

  def public_ip?({_, _, _, _, _, _, _, _} = address) do
    value = ipv6_to_integer(address)

    not Enum.any?(blocked_ipv6(), fn {network, bits} -> in_network?(value, network, bits, 128) end)
  end

  defp embedded_ipv4(high, low), do: {high >>> 8, high &&& 0xFF, low >>> 8, low &&& 0xFF}

  defp in_network?(value, network, bits, width) do
    shift = width - bits
    value >>> shift == network >>> shift
  end

  defp ipv4_to_integer({a, b, c, d}), do: (a <<< 24) + (b <<< 16) + (c <<< 8) + d

  defp ipv6_to_integer(address) do
    address |> Tuple.to_list() |> Enum.reduce(0, fn part, acc -> (acc <<< 16) + part end)
  end

  defp blocked_ipv4 do
    Enum.map(
      [
        {{0, 0, 0, 0}, 8},
        {{10, 0, 0, 0}, 8},
        {{100, 64, 0, 0}, 10},
        {{127, 0, 0, 0}, 8},
        {{169, 254, 0, 0}, 16},
        {{172, 16, 0, 0}, 12},
        {{192, 0, 0, 0}, 24},
        {{192, 0, 2, 0}, 24},
        {{192, 88, 99, 0}, 24},
        {{192, 168, 0, 0}, 16},
        {{198, 18, 0, 0}, 15},
        {{198, 51, 100, 0}, 24},
        {{203, 0, 113, 0}, 24},
        {{224, 0, 0, 0}, 4},
        {{240, 0, 0, 0}, 4}
      ],
      fn {address, bits} -> {ipv4_to_integer(address), bits} end
    )
  end

  defp blocked_ipv6 do
    Enum.map(
      [
        {{0, 0, 0, 0, 0, 0, 0, 0}, 96},
        {{0x100, 0, 0, 0, 0, 0, 0, 0}, 64},
        {{0x2001, 0, 0, 0, 0, 0, 0, 0}, 23},
        {{0x2001, 0xDB8, 0, 0, 0, 0, 0, 0}, 32},
        {{0x2002, 0, 0, 0, 0, 0, 0, 0}, 16},
        {{0xFC00, 0, 0, 0, 0, 0, 0, 0}, 7},
        {{0xFE80, 0, 0, 0, 0, 0, 0, 0}, 10},
        {{0xFEC0, 0, 0, 0, 0, 0, 0, 0}, 10},
        {{0xFF00, 0, 0, 0, 0, 0, 0, 0}, 8}
      ],
      fn {address, bits} -> {ipv6_to_integer(address), bits} end
    )
  end
end
