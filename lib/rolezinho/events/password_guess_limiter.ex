defmodule Rolezinho.Events.PasswordGuessLimiter do
  @moduledoc """
  Caps wrong event/group password guesses per client IP on the lineup image
  (`/r/<slug>.jpg?password=...`), the one password check that takes the
  password from a URL and can be scripted with plain GETs.

  Only **failures** count: an open event or a correct password never spends
  the budget, so a group repeatedly loading its own image is never throttled.
  The bucket is per IP, not per slug, so someone hammering a slug cannot lock
  the real group out of its link.

  Fixed window in ETS, same shape as `Rolezinho.Accounts.ResetRateLimiter`:
  one `{ip, count, expires_at}` row per IP, reset on read once stale.
  """

  defp table, do: :rolezinho_password_guess_limits
  defp max_failures, do: 20
  defp window_seconds, do: 15 * 60

  @doc "Creates the ETS table. Idempotent; called from `Rolezinho.Application`."
  @spec init() :: :ok
  def init do
    case :ets.whereis(table()) do
      :undefined ->
        :ets.new(table(), [:set, :public, :named_table, write_concurrency: true])
        :ok

      _tid ->
        :ok
    end
  end

  @doc """
  `:ok` while `ip` is under the cap for the current window,
  `{:error, :rate_limited, retry_after_seconds}` once it is over.
  Does not count anything.
  """
  @spec check(String.t()) :: :ok | {:error, :rate_limited, pos_integer()}
  def check(ip) when is_binary(ip) do
    now = System.system_time(:second)

    with [{^ip, count, expires_at}] when expires_at > now <- :ets.lookup(table(), ip),
         true <- count >= max_failures() do
      {:error, :rate_limited, expires_at - now}
    else
      _no_bucket_stale_or_under_cap -> :ok
    end
  end

  @doc "Counts one wrong guess from `ip`."
  @spec record_failure(String.t()) :: :ok
  def record_failure(ip) when is_binary(ip) do
    now = System.system_time(:second)

    case :ets.lookup(table(), ip) do
      [{^ip, _count, expires_at}] when expires_at > now ->
        :ets.update_counter(table(), ip, {2, 1})

      _none_or_stale ->
        :ets.insert(table(), {ip, 1, now + window_seconds()})
    end

    :ok
  end

  @doc "Test helper: erase every bucket."
  @spec reset!() :: :ok
  def reset! do
    :ok = init()
    :ets.delete_all_objects(table())
    :ok
  end
end
