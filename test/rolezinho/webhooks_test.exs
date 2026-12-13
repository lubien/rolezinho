defmodule Rolezinho.WebhooksTest do
  use Rolezinho.DataCase, async: true
  use Oban.Testing, repo: Rolezinho.Repo

  alias Rolezinho.Accounts
  alias Rolezinho.Events
  alias Rolezinho.Webhooks
  alias Rolezinho.Webhooks.DeliverWorker
  alias Rolezinho.Webhooks.Delivery
  alias Rolezinho.Webhooks.Signature
  alias Rolezinho.Webhooks.Subscription
  alias Rolezinho.Webhooks.Webhook

  defp user do
    {:ok, user} =
      Accounts.register_user(%{
        "username" => "wh#{System.unique_integer([:positive])}",
        "password" => "supersecret"
      })

    user
  end

  defp create_event(owner) do
    {:ok, event} =
      Events.create(
        %{
          "title" => "Pelada",
          "slug" => "wh-#{System.unique_integer([:positive])}",
          "main_size" => "3",
          "wait_size" => "0"
        },
        created_by_user_id: owner && owner.id
      )

    event
  end

  defp webhook(owner, url \\ "https://hooks.example.com/rolezinho") do
    {:ok, webhook} = Webhooks.create_webhook(owner, %{"name" => "Bot", "url" => url})
    webhook
  end

  defp verified_webhook(owner, url \\ "https://hooks.example.com/rolezinho") do
    owner
    |> webhook()
    |> Ecto.Changeset.change(url: url, verified_at: DateTime.utc_now(:second))
    |> Repo.update!()
  end

  defp attach(owner, event, webhook, topics \\ Rolezinho.Webhooks.Topic.all()) do
    {:ok, subscription} =
      Webhooks.put_subscription(owner, event, webhook.id, %{"topics" => topics})

    subscription
  end

  setup do
    owner = user()
    %{owner: owner, event: create_event(owner)}
  end

  describe "create_webhook/2" do
    test "starts untested, with a generated secret", %{owner: owner} do
      assert {:ok, webhook} =
               Webhooks.create_webhook(owner, %{
                 "name" => " Bot ",
                 "url" => "https://a.example.com"
               })

      assert webhook.name == "Bot"
      assert "whsec_" <> _ = webhook.secret
      assert Webhook.status(webhook) == :untested
    end

    test "rejects non-https and private URLs", %{owner: owner} do
      assert {:error, changeset} =
               Webhooks.create_webhook(owner, %{"name" => "x", "url" => "http://a.example.com"})

      assert %{url: ["must start with https://"]} = errors_on(changeset)

      assert {:error, changeset} =
               Webhooks.create_webhook(owner, %{"name" => "x", "url" => "https://10.0.0.1/hook"})

      assert %{url: ["must point to a public address"]} = errors_on(changeset)
    end

    test "never casts the secret or the lifecycle columns", %{owner: owner} do
      {:ok, webhook} =
        Webhooks.create_webhook(owner, %{
          "name" => "x",
          "url" => "https://a.example.com",
          "secret" => "mine",
          "verified_at" => "2026-01-01T00:00:00Z",
          "user_id" => 999
        })

      assert webhook.secret != "mine"
      assert webhook.verified_at == nil
      assert webhook.user_id == owner.id
    end

    test "caps webhooks per user", %{owner: owner} do
      for _ <- 1..20, do: webhook(owner)

      assert Webhooks.create_webhook(owner, %{"name" => "x", "url" => "https://a.example.com"}) ==
               {:error, :limit_reached}
    end
  end

  describe "update_webhook/2" do
    test "a new URL needs a new test", %{owner: owner} do
      webhook = verified_webhook(owner)

      assert {:ok, updated} =
               Webhooks.update_webhook(webhook, %{"url" => "https://b.example.com"})

      assert updated.verified_at == nil

      assert {:ok, renamed} =
               Webhooks.update_webhook(verified_webhook(owner), %{"name" => "Outro"})

      assert renamed.verified_at != nil
    end
  end

  describe "get_webhook/2" do
    test "doesn't find someone else's webhook", %{owner: owner} do
      webhook = webhook(owner)
      assert Webhooks.get_webhook(user(), webhook.id) == nil
      assert %Webhook{} = Webhooks.get_webhook(owner, webhook.id)
    end
  end

  describe "test_webhook/1" do
    test "a 2xx marks it ready and sends a signed ping", %{owner: owner} do
      webhook = webhook(owner)
      assert {:ok, tested} = Webhooks.test_webhook(webhook)
      assert Webhook.status(tested) == :ready

      assert_received {:webhook_delivered, _url, body, headers}
      assert %{"type" => "ping"} = Jason.decode!(body)
      headers = Map.new(headers)
      assert headers["x-rolezinho-event"] == "ping"

      ["t=" <> timestamp, "v1=" <> signature] =
        String.split(headers["x-rolezinho-signature"], ",")

      assert signature == Signature.sign(webhook.secret, body, String.to_integer(timestamp))
      assert [%Delivery{type: "ping", state: :succeeded}] = Webhooks.list_deliveries(webhook)
    end

    test "a failing endpoint stays untested", %{owner: owner} do
      webhook = webhook(owner, "https://fail.example.com")
      assert Webhooks.test_webhook(webhook) == {:error, {:http_status, 500}}
      assert Webhook.status(Repo.reload(webhook)) == :untested
    end

    test "passing again brings back an auto-disabled webhook", %{owner: owner} do
      webhook =
        owner
        |> webhook()
        |> Ecto.Changeset.change(
          auto_disabled_at: DateTime.utc_now(:second),
          consecutive_failures: 100
        )
        |> Repo.update!()

      assert Webhook.status(webhook) == :auto_disabled
      assert {:ok, tested} = Webhooks.test_webhook(webhook)
      assert Webhook.status(tested) == :ready
      assert tested.consecutive_failures == 0
    end

    test "can't be repeated within a few seconds", %{owner: owner} do
      webhook = webhook(owner)
      assert {:ok, tested} = Webhooks.test_webhook(webhook)
      assert Webhooks.test_webhook(tested) == {:error, :too_soon}
    end
  end

  describe "put_subscription/4" do
    test "only the event's owner, only with their own verified webhook", %{
      owner: owner,
      event: event
    } do
      stranger = user()
      own = verified_webhook(owner)

      assert Webhooks.put_subscription(stranger, event, own.id, %{}) == {:error, :forbidden}

      theirs = verified_webhook(stranger)
      assert Webhooks.put_subscription(owner, event, theirs.id, %{}) == {:error, :not_found}

      untested = webhook(owner)
      assert Webhooks.put_subscription(owner, event, untested.id, %{}) == {:error, :not_verified}

      assert {:ok, %Subscription{topics: ["queue"]}} =
               Webhooks.put_subscription(owner, event, own.id, %{"topics" => ["queue", "bogus"]})
    end

    test "an event without an owner can't have webhooks", %{owner: owner} do
      orphan = create_event(nil)

      assert Webhooks.put_subscription(owner, orphan, verified_webhook(owner).id, %{}) ==
               {:error, :forbidden}
    end

    test "updates an existing subscription in place", %{owner: owner, event: event} do
      webhook = verified_webhook(owner)
      first = attach(owner, event, webhook)

      assert {:ok, updated} =
               Webhooks.put_subscription(owner, event, webhook.id, %{"enabled" => false})

      assert updated.id == first.id
      refute updated.enabled
    end
  end

  describe "dispatch on event writes" do
    test "a queue change goes only to subscriptions listening to the queue", %{
      owner: owner,
      event: event
    } do
      queue_hook = verified_webhook(owner, "https://queue.example.com")
      status_hook = verified_webhook(owner, "https://status.example.com")
      attach(owner, event, queue_hook, ["queue"])
      attach(owner, event, status_hook, ["status"])

      {:ok, _event} = Events.add_to_main(event, "Ana")

      assert [job] = all_enqueued(worker: DeliverWorker)
      assert job.args["webhook_id"] == queue_hook.id
      payload = Jason.decode!(job.args["body"])
      assert payload["type"] == "event.changed"
      assert payload["changes"] == ["queue"]
      assert payload["event"]["slug"] == event.slug
      assert [%{"name" => "Ana"} | _] = payload["event"]["main"]
    end

    test "the payload never carries the password or the organizer token", %{
      owner: owner,
      event: event
    } do
      attach(owner, event, verified_webhook(owner))
      {:ok, _event} = Events.update_password(event, "segredo123")

      [job] = all_enqueued(worker: DeliverWorker)
      assert Jason.decode!(job.args["body"])["changes"] == ["details"]
      refute job.args["body"] =~ "segredo123"
      refute job.args["body"] =~ event.organizer_token
    end

    test "only the subscribed topics are listed in changes", %{owner: owner, event: event} do
      attach(owner, event, verified_webhook(owner), ["status"])
      {:ok, _event} = Events.set_status(event, :done)

      [job] = all_enqueued(worker: DeliverWorker)
      assert Jason.decode!(job.args["body"])["changes"] == ["status"]
    end

    test "paused, untested, or unsubscribed-topic webhooks get nothing", %{
      owner: owner,
      event: event
    } do
      paused = verified_webhook(owner)
      attach(owner, event, paused)
      {:ok, _} = Webhooks.set_enabled(paused, false)

      sub_paused = verified_webhook(owner)
      subscription = attach(owner, event, sub_paused)
      {:ok, _} = Webhooks.put_subscription(owner, event, sub_paused.id, %{"enabled" => false})
      assert subscription.enabled

      disabled = verified_webhook(owner)
      attach(owner, event, disabled)

      disabled
      |> Ecto.Changeset.change(verified_at: nil, auto_disabled_at: DateTime.utc_now(:second))
      |> Repo.update!()

      attach(owner, event, verified_webhook(owner), ["payments"])

      {:ok, _event} = Events.add_to_main(event, "Ana")
      assert all_enqueued(worker: DeliverWorker) == []
    end

    test "deleting the event always notifies, even without a topic", %{owner: owner, event: event} do
      attach(owner, event, verified_webhook(owner), [])
      :ok = Events.delete(event)

      [job] = all_enqueued(worker: DeliverWorker)
      payload = Jason.decode!(job.args["body"])
      assert payload["type"] == "event.deleted"
      assert payload["event"]["slug"] == event.slug
    end

    test "a webhook stops receiving once the event moves to another owner", %{
      owner: owner,
      event: event
    } do
      attach(owner, event, verified_webhook(owner))
      new_owner = user()

      {:ok, moved} = Events.set_created_by(event, new_owner.id)
      assert Repo.all(Subscription) == []
      assert all_enqueued(worker: DeliverWorker) == []

      {:ok, _} = Events.add_to_main(moved, "Ana")
      assert all_enqueued(worker: DeliverWorker) == []
    end
  end

  describe "clone" do
    test "copies subscriptions when the owner clones their own event", %{
      owner: owner,
      event: event
    } do
      webhook = verified_webhook(owner)
      attach(owner, event, webhook, ["queue", "payments"])

      {:ok, clone} = Events.clone(event, created_by_user_id: owner.id)

      assert %Subscription{topics: ["queue", "payments"], enabled: true} =
               Webhooks.get_subscription(clone, webhook.id)
    end

    test "doesn't copy them onto a clone owned by someone else", %{owner: owner, event: event} do
      webhook = verified_webhook(owner)
      attach(owner, event, webhook)

      {:ok, clone} = Events.clone(event, created_by_user_id: user().id)
      assert Webhooks.get_subscription(clone, webhook.id) == nil

      {:ok, anonymous_clone} = Events.clone(event, created_by_user_id: nil)
      assert Webhooks.get_subscription(anonymous_clone, webhook.id) == nil
    end
  end

  describe "delete_webhook/1" do
    test "removes it from every rolezinho", %{owner: owner, event: event} do
      webhook = verified_webhook(owner)
      attach(owner, event, webhook)
      attach(owner, create_event(owner), webhook)

      {:ok, _} = Webhooks.delete_webhook(webhook)
      assert Repo.all(Subscription) == []
    end
  end

  describe "DeliverWorker" do
    setup %{owner: owner, event: event} do
      %{
        attach_and_change: fn url ->
          webhook = verified_webhook(owner, url)
          attach(owner, event, webhook)
          {:ok, _} = Events.add_to_main(event, "Ana")
          [job] = all_enqueued(worker: DeliverWorker)
          {webhook, job}
        end
      }
    end

    test "delivers the exact enqueued body, signed", %{attach_and_change: attach_and_change} do
      {webhook, job} = attach_and_change.("https://ok.example.com")
      assert :ok = perform_job(DeliverWorker, job.args)

      assert_received {:webhook_delivered, "https://ok.example.com", body, _headers}
      assert body == job.args["body"]

      assert [%Delivery{state: :succeeded, response_status: 200}] =
               Webhooks.list_deliveries(webhook)
    end

    test "retries without counting a failure until the last attempt", %{
      attach_and_change: attach_and_change
    } do
      {webhook, job} = attach_and_change.("https://fail.example.com")

      assert {:error, _} = perform_job(DeliverWorker, job.args, attempt: 1)
      assert Repo.reload(webhook).consecutive_failures == 0
      assert [%Delivery{state: :pending, attempts: 1}] = Webhooks.list_deliveries(webhook)

      assert {:error, _} = perform_job(DeliverWorker, job.args, attempt: 5)
      assert Repo.reload(webhook).consecutive_failures == 1
      assert [%Delivery{state: :failed, attempts: 2}] = Webhooks.list_deliveries(webhook)
    end

    test "a blocked address fails at once, without retrying", %{
      attach_and_change: attach_and_change
    } do
      {webhook, job} = attach_and_change.("https://blocked.example.com")
      assert {:cancel, :blocked_address} = perform_job(DeliverWorker, job.args, attempt: 1)
      assert Repo.reload(webhook).consecutive_failures == 1
    end

    test "disables the webhook after too many failed deliveries in a row",
         %{attach_and_change: attach_and_change} do
      {webhook, job} = attach_and_change.("https://fail.example.com")

      webhook
      |> Ecto.Changeset.change(consecutive_failures: Webhooks.max_consecutive_failures() - 1)
      |> Repo.update!()

      perform_job(DeliverWorker, job.args, attempt: 5)

      disabled = Repo.reload(webhook)
      assert Webhook.status(disabled) == :auto_disabled
    end

    test "a success resets the failure streak", %{attach_and_change: attach_and_change} do
      {webhook, job} = attach_and_change.("https://ok.example.com")
      webhook |> Ecto.Changeset.change(consecutive_failures: 7) |> Repo.update!()

      assert :ok = perform_job(DeliverWorker, job.args)
      assert Repo.reload(webhook).consecutive_failures == 0
    end

    test "skips a webhook paused after the job was queued", %{
      attach_and_change: attach_and_change
    } do
      {webhook, job} = attach_and_change.("https://ok.example.com")
      {:ok, _} = Webhooks.set_enabled(webhook, false)

      assert :ok = perform_job(DeliverWorker, job.args)
      refute_received {:webhook_delivered, _, _, _}
      assert [%Delivery{state: :skipped}] = Webhooks.list_deliveries(webhook)
    end

    test "a deleted webhook is a no-op", %{attach_and_change: attach_and_change} do
      {webhook, job} = attach_and_change.("https://ok.example.com")
      {:ok, _} = Webhooks.delete_webhook(webhook)

      assert :ok = perform_job(DeliverWorker, job.args)
      refute_received {:webhook_delivered, _, _, _}
    end
  end

  describe "delivery log" do
    test "keeps only the most recent deliveries per webhook", %{owner: owner, event: event} do
      webhook = verified_webhook(owner)
      attach(owner, event, webhook)

      for i <- 1..(Webhooks.max_logged_deliveries() + 3) do
        {:ok, _} = Events.update_details(Repo.reload(event), %{"title" => "Pelada #{i}"})
      end

      assert length(Webhooks.list_deliveries(webhook)) == Webhooks.max_logged_deliveries()
      assert Repo.aggregate(Delivery, :count) == Webhooks.max_logged_deliveries()
    end
  end
end
