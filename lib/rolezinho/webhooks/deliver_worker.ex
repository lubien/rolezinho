defmodule Rolezinho.Webhooks.DeliverWorker do
  @moduledoc """
  Delivers one webhook payload, retrying transient failures.

  The body is encoded once, when the change is dispatched, and carried in
  the job's args; it is signed at send time, so every retry carries a fresh
  timestamp over the same bytes.

  A delivery fails as a whole only after its last attempt (or straight
  away when retrying can't help: the address is blocked or the URL is
  invalid). Only then does it count toward the webhook's failure streak
  (`Rolezinho.Webhooks.record_failure/1`). A webhook paused or disabled
  while the job waited is skipped without counting.
  """
  use Oban.Worker, queue: :webhooks, max_attempts: 5

  alias Rolezinho.Webhooks
  alias Rolezinho.Webhooks.Delivery
  alias Rolezinho.Webhooks.Webhook

  @impl Oban.Worker
  def perform(%Oban.Job{args: args, attempt: attempt, max_attempts: max_attempts}) do
    %{"delivery_id" => delivery_id, "webhook_id" => webhook_id, "type" => type, "body" => body} =
      args

    delivery = Webhooks.get_delivery(delivery_id) || %Delivery{id: delivery_id}

    case Webhooks.get_webhook_by_id(webhook_id) do
      nil ->
        :ok

      %Webhook{} = webhook ->
        if Webhook.ready?(webhook) do
          deliver(webhook, delivery, type, body, attempt >= max_attempts)
        else
          record(delivery, :skipped, nil, :webhook_not_ready)
          :ok
        end
    end
  end

  defp deliver(webhook, delivery, type, body, last_attempt?) do
    case Webhooks.send_signed(webhook, delivery, type, body) do
      {:ok, status} when status in 200..299 ->
        record(delivery, :succeeded, status, nil)
        Webhooks.record_success(webhook)

      {:ok, status} ->
        fail(webhook, delivery, status, {:http_status, status}, last_attempt?)

      {:error, reason} when reason in [:blocked_address, :invalid_url] ->
        fail(webhook, delivery, nil, reason, true)
        {:cancel, reason}

      {:error, reason} ->
        fail(webhook, delivery, nil, reason, last_attempt?)
    end
  end

  defp fail(_webhook, delivery, status, reason, false = _last_attempt?) do
    record(delivery, :pending, status, error_reason(reason))
    {:error, reason}
  end

  defp fail(webhook, delivery, status, reason, true = _last_attempt?) do
    record(delivery, :failed, status, error_reason(reason))
    Webhooks.record_failure(webhook)
    {:error, reason}
  end

  defp error_reason({:http_status, _status}), do: nil
  defp error_reason(reason), do: reason

  # The log row may have been pruned while the job waited; the delivery
  # still goes out, it just isn't logged.
  defp record(%Delivery{__meta__: %{state: :loaded}} = delivery, state, status, reason) do
    Webhooks.finish_delivery!(delivery, state, status, reason)
  end

  defp record(%Delivery{}, _state, _status, _reason), do: :ok
end
