defmodule RolezinhoWeb.WebhooksLiveTest do
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Accounts
  alias Rolezinho.Events
  alias Rolezinho.Repo
  alias Rolezinho.Webhooks
  alias Rolezinho.Webhooks.Webhook

  defp register do
    {:ok, user} =
      Accounts.register_user(%{
        "username" => "whui#{System.unique_integer([:positive])}",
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
          "slug" => "whui-#{System.unique_integer([:positive])}",
          "main_size" => "3",
          "wait_size" => "0"
        },
        created_by_user_id: owner.id
      )

    event
  end

  defp verified_webhook(owner, name \\ "Bot") do
    {:ok, webhook} =
      Webhooks.create_webhook(owner, %{"name" => name, "url" => "https://hooks.example.com"})

    webhook |> Ecto.Changeset.change(verified_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

  describe "/me/webhooks" do
    test "bounces anonymous visitors to sign-in", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: to}}} = live(conn, ~p"/me/webhooks")
      assert String.starts_with?(to, "/entrar?")
    end

    test "is linked from settings", %{conn: conn} do
      {:ok, view, _html} = live(signed_in(conn, register()), ~p"/me")
      assert has_element?(view, "#settings-webhooks-link")
    end

    test "shows the empty state, then the user's webhooks only", %{conn: conn} do
      user = register()
      {:ok, view, _html} = live(signed_in(conn, user), ~p"/me/webhooks")
      assert has_element?(view, "#webhooks-empty")
      assert has_element?(view, ~s{#webhooks-docs-link[href="/docs/webhooks"]})

      mine = verified_webhook(user)
      theirs = verified_webhook(register())

      {:ok, view, _html} = live(signed_in(conn, user), ~p"/me/webhooks")
      assert has_element?(view, "#webhook-#{mine.id}")
      refute has_element?(view, "#webhook-#{theirs.id}")
    end
  end

  describe "create and test" do
    test "creates an untested webhook, then the test makes it ready", %{conn: conn} do
      user = register()
      conn = signed_in(conn, user)
      {:ok, view, _html} = live(conn, ~p"/me/webhooks/novo")

      assert {:error, {:live_redirect, %{to: "/me/webhooks/" <> id}}} =
               view
               |> form("#webhook-form",
                 webhook: %{name: "Bot", url: "https://hooks.example.com/x"}
               )
               |> render_submit()

      {:ok, view, _html} = live(conn, ~p"/me/webhooks/#{id}")
      assert has_element?(view, "#webhook-status [data-status=untested]")

      view |> element("#test-webhook") |> render_click()
      render_async(view)

      assert has_element?(view, "#webhook-status [data-status=ready]")
      assert Webhook.status(Repo.get!(Webhook, String.to_integer(id))) == :ready
    end

    test "shows the validation error for a private URL", %{conn: conn} do
      {:ok, view, _html} = live(signed_in(conn, register()), ~p"/me/webhooks/novo")

      html =
        view
        |> form("#webhook-form", webhook: %{name: "Bot", url: "https://127.0.0.1/x"})
        |> render_submit()

      assert html =~ "must point to a public address"
      assert Repo.aggregate(Webhook, :count) == 0
    end
  end

  describe "/me/webhooks/:id" do
    test "someone else's webhook is not found and its URL never renders", %{conn: conn} do
      theirs = verified_webhook(register())

      assert {:error, {:live_redirect, %{to: "/me/webhooks"}}} =
               live(signed_in(conn, register()), ~p"/me/webhooks/#{theirs.id}")
    end

    test "the secret is hidden until asked for", %{conn: conn} do
      user = register()
      webhook = verified_webhook(user)
      {:ok, view, html} = live(signed_in(conn, user), ~p"/me/webhooks/#{webhook.id}")

      refute html =~ webhook.secret
      assert view |> element("#toggle-secret") |> render_click() =~ webhook.secret
    end

    test "pauses everywhere, and deleting removes it from its rolês", %{conn: conn} do
      user = register()
      webhook = verified_webhook(user)
      event = create_event(user)
      {:ok, _} = Webhooks.put_subscription(user, event, webhook.id, %{"topics" => ["queue"]})

      {:ok, view, _html} = live(signed_in(conn, user), ~p"/me/webhooks/#{webhook.id}")
      assert has_element?(view, "#webhook-events")

      view |> element("#toggle-webhook") |> render_click()
      assert has_element?(view, "#webhook-status [data-status=paused]")

      assert {:error, {:live_redirect, %{to: "/me/webhooks"}}} =
               view |> element("#delete-webhook") |> render_click()

      assert Webhooks.get_subscription(event, webhook.id) == nil
    end
  end
end
