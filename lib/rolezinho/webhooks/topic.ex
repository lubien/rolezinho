defmodule Rolezinho.Webhooks.Topic do
  @moduledoc """
  The kinds of change a subscription can listen to. Topics are stored as
  strings in `webhook_subscriptions.topics` and travel as strings in the
  payload's `changes` list; this module is the closed list of valid values.

    * `"queue"` — who is on the main list or the waitlist, their answers,
      the list sizes.
    * `"payments"` — attendee payment marks and contributions.
    * `"status"` — the event's status and its hidden flag.
    * `"details"` — everything else: title, texts, date, place, slug,
      password, form fields, and the payment setup (price, split, Pix).

  Deletion is not a topic: every subscription hears about it, since a
  receiver that misses it keeps stale data forever.
  """

  @doc "Every valid topic, in display order."
  @spec all() :: [String.t()]
  def all, do: ["queue", "payments", "status", "details"]

  @doc "Keeps only known topics, deduplicated, in display order."
  @spec normalize([term()]) :: [String.t()]
  def normalize(topics) when is_list(topics), do: Enum.filter(all(), &(&1 in topics))
end
