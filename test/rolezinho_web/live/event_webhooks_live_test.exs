defmodule RolezinhoWeb.EventWebhooksLiveTest do
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Accounts
  alias Rolezinho.Events
  alias Rolezinho.Repo
  alias Rolezinho.Webhooks

  defp register do
    {:ok, user} =
      Accounts.register_user(%{
        "username" => "ewh#{System.unique_integer([:positive])}",
        "password" => "supersecret"
      })

    user
  end

  defp signed_in(conn, user) do
    conn
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_session(:current_user_id, user.id)
  end

  defp create_event(owner) do
    {:ok, event} =
      Events.create(
        %{
          "title" => "Pelada",
          "slug" => "ewh-#{System.unique_integer([:positive])}",
          "main_size" => "3",
          "wait_size" => "0"
        },
        created_by_user_id: owner.id
      )

    event
  end

  defp webhook(owner, verified?) do
    {:ok, webhook} =
      Webhooks.create_webhook(owner, %{"name" => "Bot", "url" => "https://hooks.example.com"})

    if verified?,
      do:
        webhook |> Ecto.Changeset.change(verified_at: DateTime.utc_now(:second)) |> Repo.update!(),
      else: webhook
  end

  setup do
    owner = register()
    %{owner: owner, event: create_event(owner)}
  end

  describe "access" do
    test "anonymous visitors go to sign-in", %{conn: conn, event: event} do
      assert {:error, {:live_redirect, %{to: "/entrar?" <> _}}} =
               live(conn, ~p"/admin/r/#{event.slug}/webhooks")
    end

    test "a signed-in non-owner is sent back to the event", %{conn: conn, event: event} do
      assert {:error, {:live_redirect, %{to: to}}} =
               live(signed_in(conn, register()), ~p"/admin/r/#{event.slug}/webhooks")

      assert to == "/r/#{event.slug}"
    end

    test "the admin flag alone is not ownership", %{conn: conn, event: event} do
      conn =
        conn
        |> signed_in(register())
        |> Plug.Conn.put_session(:admin?, true)

      assert {:error, {:live_redirect, %{to: to}}} =
               live(conn, ~p"/admin/r/#{event.slug}/webhooks")

      assert to == "/r/#{event.slug}"
    end

    test "the edit page links here only for the owner", %{conn: conn, owner: owner, event: event} do
      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/admin/r/#{event.slug}/edit")
      assert has_element?(view, "#event-webhooks-link")

      admin_conn =
        conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:admin?, true)

      {:ok, view, _html} = live(admin_conn, ~p"/admin/r/#{event.slug}/edit")
      refute has_element?(view, "#event-webhooks-link")
    end
  end

  describe "attaching" do
    test "attaches with every topic, toggles one off, pauses, and detaches",
         %{conn: conn, owner: owner, event: event} do
      webhook = webhook(owner, true)
      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/admin/r/#{event.slug}/webhooks")

      view |> element("#attach-#{webhook.id}") |> render_click()

      assert %{topics: ["queue", "payments", "status", "details"]} =
               Webhooks.get_subscription(event, webhook.id)

      view |> element("#event-webhook-#{webhook.id} button", "Pagamentos") |> render_click()

      assert %{topics: ["queue", "status", "details"]} =
               Webhooks.get_subscription(event, webhook.id)

      view |> element("#toggle-#{webhook.id}") |> render_click()
      assert %{enabled: false} = Webhooks.get_subscription(event, webhook.id)

      view |> element("#detach-#{webhook.id}") |> render_click()
      assert Webhooks.get_subscription(event, webhook.id) == nil
    end

    test "an untested webhook can't be attached", %{conn: conn, owner: owner, event: event} do
      webhook = webhook(owner, false)
      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/admin/r/#{event.slug}/webhooks")

      refute has_element?(view, "#attach-#{webhook.id}")
      render_click(view, "attach", %{"webhook" => to_string(webhook.id)})
      assert Webhooks.get_subscription(event, webhook.id) == nil
    end

    test "a forged event for someone else's webhook changes nothing",
         %{conn: conn, owner: owner, event: event} do
      theirs = webhook(register(), true)
      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/admin/r/#{event.slug}/webhooks")

      render_click(view, "attach", %{"webhook" => to_string(theirs.id)})
      assert Webhooks.get_subscription(event, theirs.id) == nil
    end

    test "re-checks ownership on every event", %{conn: conn, owner: owner, event: event} do
      webhook = webhook(owner, true)
      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/admin/r/#{event.slug}/webhooks")

      {:ok, _} = Events.set_created_by(event, register().id)

      assert {:error, {:live_redirect, %{to: to}}} =
               view |> element("#attach-#{webhook.id}") |> render_click()

      assert to == "/r/#{event.slug}"
      assert Webhooks.get_subscription(event, webhook.id) == nil
    end
  end
end
