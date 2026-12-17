defmodule Rolezinho.Webhooks do
  @moduledoc """
  Outgoing webhooks for rolezinho owners.

  A signed-in user registers webhooks in their settings, proves each one
  answers with the test button, and attaches them to rolezinhos they own,
  picking topics per rolezinho (`Rolezinho.Webhooks.Topic`). When an event
  changes, `Rolezinho.Events` calls `dispatch_change/2`; matching
  subscriptions each get one signed POST, delivered by
  `Rolezinho.Webhooks.DeliverWorker` through Oban.

  Who may use a webhook on an event: only the event's owner — the user in
  `events.created_by_user_id` — and only with their own webhooks. Organizer
  tokens and the admin bypass don't count: the webhook sends the event's
  data to an address of the owner's choosing. Ownership is re-checked when
  deliveries are dispatched, and an ownership move drops the previous
  owner's subscriptions (`drop_foreign_subscriptions/1`).

  A delivery goes out only when the webhook is ready (verified and on) and
  its subscription is on. After `max_consecutive_failures/0` deliveries in
  a row fail (each after all its retries), the webhook disables itself and
  has to pass the test again.
  """

  import Ecto.Query

  alias Rolezinho.Accounts.User
  alias Rolezinho.Event
  alias Rolezinho.Events.Changes
  alias Rolezinho.Repo
  alias Rolezinho.Webhooks.Client
  alias Rolezinho.Webhooks.DeliverWorker
  alias Rolezinho.Webhooks.Delivery
  alias Rolezinho.Webhooks.Signature
  alias Rolezinho.Webhooks.Subscription
  alias Rolezinho.Webhooks.Webhook

  @doc "Failed deliveries in a row that disable a webhook."
  @spec max_consecutive_failures() :: pos_integer()
  def max_consecutive_failures, do: 100

  @doc "How many recent deliveries are kept per webhook."
  @spec max_logged_deliveries() :: pos_integer()
  def max_logged_deliveries, do: 20

  defp max_webhooks_per_user, do: 20
  defp test_cooldown_seconds, do: 10

  # ---------- Webhooks ----------

  @doc "The user's webhooks, oldest first."
  @spec list_webhooks(User.t()) :: [Webhook.t()]
  def list_webhooks(%User{id: user_id}) do
    Repo.all(from w in Webhook, where: w.user_id == ^user_id, order_by: [asc: w.id])
  end

  @doc "The user's webhook with `id`, or `nil` (also for someone else's)."
  @spec get_webhook(User.t(), integer()) :: Webhook.t() | nil
  def get_webhook(%User{id: user_id}, id) when is_integer(id) do
    Repo.get_by(Webhook, id: id, user_id: user_id)
  end

  @doc "A changeset for the webhook form."
  @spec change_webhook(Webhook.t(), map()) :: Ecto.Changeset.t()
  def change_webhook(%Webhook{} = webhook, attrs \\ %{}), do: Webhook.changeset(webhook, attrs)

  @doc """
  Registers a webhook for `user`. It starts untested: it receives nothing
  until `test_webhook/1` succeeds.
  """
  @spec create_webhook(User.t(), map()) ::
          {:ok, Webhook.t()} | {:error, Ecto.Changeset.t()} | {:error, :limit_reached}
  def create_webhook(%User{id: user_id}, attrs) when is_map(attrs) do
    if Repo.aggregate(from(w in Webhook, where: w.user_id == ^user_id), :count) >=
         max_webhooks_per_user() do
      {:error, :limit_reached}
    else
      %Webhook{user_id: user_id, secret: Signature.generate_secret()}
      |> Webhook.changeset(attrs)
      |> Repo.insert()
    end
  end

  @doc "Updates name and URL. A new URL needs a new test."
  @spec update_webhook(Webhook.t(), map()) :: {:ok, Webhook.t()} | {:error, Ecto.Changeset.t()}
  def update_webhook(%Webhook{} = webhook, attrs) when is_map(attrs) do
    webhook |> Webhook.changeset(attrs) |> Repo.update()
  end

  @doc "Pauses or resumes a webhook everywhere it is attached."
  @spec set_enabled(Webhook.t(), boolean()) :: {:ok, Webhook.t()} | {:error, Ecto.Changeset.t()}
  def set_enabled(%Webhook{} = webhook, enabled?) when is_boolean(enabled?) do
    webhook |> Ecto.Changeset.change(enabled: enabled?) |> Repo.update()
  end

  @doc "Deletes a webhook; the database removes it from every rolezinho."
  @spec delete_webhook(Webhook.t()) :: {:ok, Webhook.t()} | {:error, Ecto.Changeset.t()}
  def delete_webhook(%Webhook{} = webhook), do: Repo.delete(webhook)

  @doc """
  Sends a signed `ping` to the webhook right now and waits for the answer.
  A 2xx marks it ready — verified, back on if it had disabled itself, its
  failure count cleared. Anything else leaves it as it was.

  Limited to one test per webhook every few seconds, so the button can't be
  used to make our server hit an address in a loop.
  """
  @spec test_webhook(Webhook.t()) ::
          {:ok, Webhook.t()}
          | {:error, :too_soon}
          | {:error, {:http_status, non_neg_integer()} | Client.error()}
  def test_webhook(%Webhook{} = webhook) do
    now = DateTime.utc_now(:second)

    if recently_tested?(webhook, now) do
      {:error, :too_soon}
    else
      webhook = webhook |> Ecto.Changeset.change(last_tested_at: now) |> Repo.update!()
      delivery = insert_delivery!(webhook, "ping", nil)
      body = encode_payload(delivery, "ping", now, %{})

      case send_signed(webhook, delivery, "ping", body) do
        {:ok, status} when status in 200..299 ->
          finish_delivery!(delivery, :succeeded, status, nil)

          webhook
          |> Ecto.Changeset.change(
            verified_at: now,
            auto_disabled_at: nil,
            consecutive_failures: 0
          )
          |> Repo.update()

        {:ok, status} ->
          finish_delivery!(delivery, :failed, status, nil)
          {:error, {:http_status, status}}

        {:error, reason} ->
          finish_delivery!(delivery, :failed, nil, reason)
          {:error, reason}
      end
    end
  end

  defp recently_tested?(%Webhook{last_tested_at: nil}, _now), do: false

  defp recently_tested?(%Webhook{last_tested_at: tested_at}, now),
    do: DateTime.diff(now, tested_at) < test_cooldown_seconds()

  # ---------- Subscriptions ----------

  @doc """
  The user's webhooks, each with its subscription on `event` (or `nil` in
  `:subscription` when not attached). For the per-rolezinho settings page.
  """
  @spec list_for_event(User.t(), Event.t()) :: [
          %{webhook: Webhook.t(), subscription: Subscription.t() | nil}
        ]
  def list_for_event(%User{} = user, %Event{id: event_id}) do
    subscriptions =
      from(s in Subscription, where: s.event_id == ^event_id)
      |> Repo.all()
      |> Map.new(&{&1.webhook_id, &1})

    user
    |> list_webhooks()
    |> Enum.map(&%{webhook: &1, subscription: Map.get(subscriptions, &1.id)})
  end

  @doc "The subscription of webhook `webhook_id` on `event`, or `nil`."
  @spec get_subscription(Event.t(), integer()) :: Subscription.t() | nil
  def get_subscription(%Event{id: event_id}, webhook_id) when is_integer(webhook_id) do
    Repo.get_by(Subscription, event_id: event_id, webhook_id: webhook_id)
  end

  @doc "The rolezinhos `webhook` is attached to, most recent first, with each subscription."
  @spec list_subscribed_events(Webhook.t()) :: [Subscription.t()]
  def list_subscribed_events(%Webhook{id: webhook_id}) do
    Repo.all(
      from s in Subscription,
        join: e in assoc(s, :event),
        where: s.webhook_id == ^webhook_id,
        order_by: [desc: e.id],
        preload: [event: e]
    )
  end

  @doc """
  Attaches the user's webhook to `event` or updates the attachment's topics
  and pause flag. Only the event's owner may, only with their own webhook,
  and a webhook can only be attached once it has passed its test.
  """
  @spec put_subscription(User.t(), Event.t(), integer(), map()) ::
          {:ok, Subscription.t()}
          | {:error, :forbidden | :not_found | :not_verified}
          | {:error, Ecto.Changeset.t()}
  def put_subscription(%User{} = user, %Event{} = event, webhook_id, attrs) when is_map(attrs) do
    with :ok <- ensure_owner(user, event),
         %Webhook{} = webhook <- get_webhook(user, webhook_id) || {:error, :not_found} do
      case Repo.get_by(Subscription, webhook_id: webhook.id, event_id: event.id) do
        %Subscription{} = subscription ->
          subscription |> Subscription.changeset(attrs) |> Repo.update()

        nil when webhook.verified_at == nil ->
          {:error, :not_verified}

        nil ->
          %Subscription{webhook_id: webhook.id, event_id: event.id}
          |> Subscription.changeset(attrs)
          |> Repo.insert()
      end
    end
  end

  @doc "Detaches the user's webhook from `event`. Not attached is a no-op."
  @spec remove_subscription(User.t(), Event.t(), integer()) :: :ok | {:error, :forbidden}
  def remove_subscription(%User{} = user, %Event{} = event, webhook_id)
      when is_integer(webhook_id) do
    with :ok <- ensure_owner(user, event) do
      from(s in Subscription,
        join: w in assoc(s, :webhook),
        where: s.event_id == ^event.id and s.webhook_id == ^webhook_id and w.user_id == ^user.id
      )
      |> Repo.delete_all()

      :ok
    end
  end

  @doc "Whether `user` may manage webhooks on `event`: only its owner."
  @spec owner?(User.t() | nil, Event.t()) :: boolean()
  def owner?(%User{id: user_id}, %Event{created_by_user_id: user_id}) when is_integer(user_id),
    do: true

  def owner?(_user, _event), do: false

  defp ensure_owner(user, event), do: if(owner?(user, event), do: :ok, else: {:error, :forbidden})

  @doc """
  Copies `source`'s subscriptions onto its clone — only when both have the
  same owner. A clone made by someone else belongs to them, and the
  source owner's webhooks are not theirs to receive.
  """
  @spec copy_subscriptions(Event.t(), Event.t()) :: :ok
  def copy_subscriptions(
        %Event{created_by_user_id: owner_id} = source,
        %Event{created_by_user_id: owner_id} = clone
      )
      when is_integer(owner_id) do
    now = DateTime.utc_now(:second)

    rows =
      from(s in Subscription,
        join: w in assoc(s, :webhook),
        where: s.event_id == ^source.id and w.user_id == ^owner_id,
        select: %{webhook_id: s.webhook_id, topics: s.topics, enabled: s.enabled}
      )
      |> Repo.all()
      |> Enum.map(&Map.merge(&1, %{event_id: clone.id, inserted_at: now, updated_at: now}))

    Repo.insert_all(Subscription, rows)
    :ok
  end

  def copy_subscriptions(%Event{}, %Event{}), do: :ok

  @doc """
  Deletes subscriptions on `event` whose webhook doesn't belong to its
  current owner. Called after the event's owner changes.
  """
  @spec drop_foreign_subscriptions(Event.t()) :: :ok
  def drop_foreign_subscriptions(%Event{id: event_id, created_by_user_id: owner_id}) do
    foreign_webhooks =
      case owner_id do
        nil -> from(w in Webhook, select: w.id)
        owner_id -> from(w in Webhook, where: w.user_id != ^owner_id, select: w.id)
      end

    from(s in Subscription,
      where: s.event_id == ^event_id and s.webhook_id in subquery(foreign_webhooks)
    )
    |> Repo.delete_all()

    :ok
  end

  # ---------- Dispatch ----------

  @doc """
  Enqueues an `event.changed` delivery for every ready subscription on the
  event that listens to at least one of the topics that changed between
  `old` and `new`. The payload's `changes` lists only the topics that
  subscription asked for.
  """
  @spec dispatch_change(Event.t(), Event.t()) :: :ok
  def dispatch_change(%Event{} = old, %Event{} = new) do
    with [_ | _] = changed <- Changes.classify(old, new),
         [_ | _] = targets <- deliverable_subscriptions(new) do
      occurred_at = DateTime.utc_now(:second)
      snapshot = snapshot(new)

      for %Subscription{webhook: webhook, topics: topics} <- targets,
          [_ | _] = matched <- [Enum.filter(changed, &(&1 in topics))] do
        enqueue(webhook, "event.changed", new.slug, occurred_at, %{
          changes: matched,
          event: snapshot
        })
      end
    end

    :ok
  end

  @doc """
  The subscriptions that must hear about `event`'s deletion. Read before the
  row is deleted, since deleting it removes them.
  """
  @spec deletion_targets(Event.t()) :: [Subscription.t()]
  def deletion_targets(%Event{} = event), do: deliverable_subscriptions(event)

  @doc "Enqueues `event.deleted` to every target from `deletion_targets/1`."
  @spec dispatch_deleted(Event.t(), [Subscription.t()]) :: :ok
  def dispatch_deleted(%Event{}, []), do: :ok

  def dispatch_deleted(%Event{} = event, targets) do
    occurred_at = DateTime.utc_now(:second)
    snapshot = snapshot(event)

    Enum.each(targets, fn %Subscription{webhook: webhook} ->
      enqueue(webhook, "event.deleted", event.slug, occurred_at, %{event: snapshot})
    end)
  end

  defp deliverable_subscriptions(%Event{created_by_user_id: nil}), do: []

  defp deliverable_subscriptions(%Event{id: event_id, created_by_user_id: owner_id}) do
    from(s in Subscription,
      join: w in assoc(s, :webhook),
      where:
        s.event_id == ^event_id and s.enabled and w.user_id == ^owner_id and w.enabled and
          not is_nil(w.verified_at),
      preload: [webhook: w]
    )
    |> Repo.all()
  end

  defp snapshot(%Event{} = event) do
    event |> Repo.preload(:group) |> RolezinhoWeb.Api.Helpers.event_full()
  end

  defp enqueue(webhook, type, event_slug, occurred_at, data) do
    delivery = insert_delivery!(webhook, type, event_slug)
    body = encode_payload(delivery, type, occurred_at, data)

    %{delivery_id: delivery.id, webhook_id: webhook.id, type: type, body: body}
    |> DeliverWorker.new()
    |> Oban.insert!()
  end

  defp encode_payload(%Delivery{id: id}, type, occurred_at, data) do
    %{id: id, type: type, occurred_at: DateTime.to_iso8601(occurred_at)}
    |> Map.merge(data)
    |> Jason.encode!()
  end

  # ---------- Delivery ----------

  @doc """
  Signs and POSTs `body` to the webhook. Used by the worker and by
  `test_webhook/1`; returns what the client returned.
  """
  @spec send_signed(Webhook.t(), Delivery.t(), String.t(), String.t()) ::
          {:ok, non_neg_integer()} | {:error, Client.error()}
  def send_signed(%Webhook{} = webhook, %Delivery{id: delivery_id}, type, body) do
    headers = [
      {"content-type", "application/json"},
      {"user-agent", "Rolezinho-Webhooks/1"},
      {"x-rolezinho-delivery", Integer.to_string(delivery_id)},
      {"x-rolezinho-event", type},
      {"x-rolezinho-signature", Signature.header(webhook.secret, body, System.os_time(:second))}
    ]

    Client.impl().post(webhook.url, body, headers)
  end

  @doc "The user's webhook's most recent deliveries, newest first."
  @spec list_deliveries(Webhook.t()) :: [Delivery.t()]
  def list_deliveries(%Webhook{id: webhook_id}) do
    Repo.all(
      from d in Delivery,
        where: d.webhook_id == ^webhook_id,
        order_by: [desc: d.id],
        limit: ^max_logged_deliveries()
    )
  end

  @doc false
  @spec get_delivery(integer()) :: Delivery.t() | nil
  def get_delivery(id), do: Repo.get(Delivery, id)

  @doc false
  @spec get_webhook_by_id(integer()) :: Webhook.t() | nil
  def get_webhook_by_id(id), do: Repo.get(Webhook, id)

  @doc """
  Clears a webhook's failure streak after a successful delivery.
  """
  @spec record_success(Webhook.t()) :: :ok
  def record_success(%Webhook{id: id}) do
    from(w in Webhook, where: w.id == ^id and w.consecutive_failures != 0)
    |> Repo.update_all(set: [consecutive_failures: 0])

    :ok
  end

  @doc """
  Counts a failed delivery (after its last retry). At
  `max_consecutive_failures/0` the webhook disables itself: it goes back to
  needing a successful test.
  """
  @spec record_failure(Webhook.t()) :: :ok | :disabled
  def record_failure(%Webhook{id: id}) do
    {_count, [failures]} =
      from(w in Webhook, where: w.id == ^id, select: w.consecutive_failures)
      |> Repo.update_all(inc: [consecutive_failures: 1])

    if failures >= max_consecutive_failures() do
      from(w in Webhook, where: w.id == ^id and not is_nil(w.verified_at))
      |> Repo.update_all(set: [verified_at: nil, auto_disabled_at: DateTime.utc_now(:second)])

      :disabled
    else
      :ok
    end
  end

  defp insert_delivery!(%Webhook{id: webhook_id}, type, event_slug) do
    delivery =
      Repo.insert!(%Delivery{
        webhook_id: webhook_id,
        type: type,
        event_slug: event_slug,
        state: :pending
      })

    prune_deliveries(webhook_id)
    delivery
  end

  defp prune_deliveries(webhook_id) do
    keep =
      from d in Delivery,
        where: d.webhook_id == ^webhook_id,
        order_by: [desc: d.id],
        limit: ^max_logged_deliveries(),
        select: d.id

    from(d in Delivery, where: d.webhook_id == ^webhook_id and d.id not in subquery(keep))
    |> Repo.delete_all()
  end

  @doc """
  Records one attempt's outcome on the delivery log row. `state` stays
  `:pending` while retries remain.
  """
  @spec finish_delivery!(
          Delivery.t(),
          :pending | :succeeded | :failed | :skipped,
          integer() | nil,
          term()
        ) :: Delivery.t()
  def finish_delivery!(%Delivery{} = delivery, state, status, reason) do
    delivery
    |> Ecto.Changeset.change(
      state: state,
      attempts: delivery.attempts + 1,
      response_status: status,
      error: reason && error_label(reason)
    )
    |> Repo.update!()
  end

  @doc "A short, owner-safe description of a delivery error."
  @spec error_label(term()) :: String.t()
  def error_label(:blocked_address), do: "address not allowed"
  def error_label(:unresolvable), do: "host not found"
  def error_label(:invalid_url), do: "invalid URL"
  def error_label(:timeout), do: "timed out"
  def error_label(:connection_refused), do: "connection refused"
  def error_label(:tls_error), do: "TLS error"
  def error_label(:webhook_not_ready), do: "webhook paused or disabled"
  def error_label(_reason), do: "connection failed"
end
