defmodule Rolezinho.Events.Changes do
  @moduledoc """
  Classifies what a write did to an event, by comparing the row before and
  after, into the webhook topics of `Rolezinho.Webhooks.Topic`.

  Comparing states instead of tagging each write function means one rule
  for every write path, including the ones that touch several things at
  once (`Events.save/1`, `Events.apply_chat_update/2`).

  Field buckets:

    * attendee rows — `paid` and `contributed_cents` are `"payments"`; the
      rest of the row (who, answers, order) is `"queue"`. A row's own
      `pix_key` is payment information too.
    * `main_capacity`, `wait_enabled`, `auto_promote` — `"queue"`.
    * `status`, `hidden` — `"status"`.
    * bookkeeping that is not the event's content (`updated_at`,
      `inserted_at`, `organizer_token`, `created_by_user_id`) — ignored.
    * every other field — `"details"`. A field added later lands here by
      default rather than going unreported.
  """

  alias Rolezinho.Event
  alias Rolezinho.Webhooks.Topic

  @doc "The topics that differ between `old` and `new`, in `Topic.all/0` order."
  @spec classify(Event.t(), Event.t()) :: [String.t()]
  def classify(%Event{} = old, %Event{} = new) do
    field_topics =
      for field <- Event.__schema__(:fields),
          field not in ignored_fields(),
          Map.fetch!(old, field) != Map.fetch!(new, field),
          topic <- field_topics(field, Map.fetch!(old, field), Map.fetch!(new, field)),
          do: topic

    Topic.normalize(field_topics)
  end

  defp ignored_fields, do: [:id, :inserted_at, :updated_at, :organizer_token, :created_by_user_id]

  defp field_topics(list, old_rows, new_rows) when list in [:main_list, :wait_list] do
    queue =
      if Enum.map(old_rows, &queue_view/1) != Enum.map(new_rows, &queue_view/1),
        do: ["queue"],
        else: []

    payments =
      if Enum.map(old_rows, &payment_view/1) != Enum.map(new_rows, &payment_view/1),
        do: ["payments"],
        else: []

    queue ++ payments
  end

  defp field_topics(field, _old, _new)
       when field in [:main_capacity, :wait_enabled, :auto_promote],
       do: ["queue"]

  defp field_topics(field, _old, _new) when field in [:status, :hidden], do: ["status"]
  defp field_topics(_field, _old, _new), do: ["details"]

  defp queue_view(row), do: {row.name, row.participant_id, row.user_id, row.joined_at, row.values}
  defp payment_view(row), do: {row.paid, row.contributed_cents, row.pix_key}
end
