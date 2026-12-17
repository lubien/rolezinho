defmodule Rolezinho.Webhooks.TestClient do
  @moduledoc """
  In-memory `Rolezinho.Webhooks.Client` for tests. Answers by URL:

    * contains `"fail"` — HTTP 500.
    * contains `"down"` — `{:error, :timeout}`.
    * contains `"blocked"` — `{:error, :blocked_address}`.
    * anything else — HTTP 200, and sends
      `{:webhook_delivered, url, body, headers}` to the calling process
      (Oban runs jobs inline under `perform_job/2` and `drain_queue/1`).
  """
  @behaviour Rolezinho.Webhooks.Client

  @impl true
  def post(url, body, headers) do
    cond do
      String.contains?(url, "fail") ->
        {:ok, 500}

      String.contains?(url, "down") ->
        {:error, :timeout}

      String.contains?(url, "blocked") ->
        {:error, :blocked_address}

      true ->
        send(self(), {:webhook_delivered, url, body, headers})
        {:ok, 200}
    end
  end
end
