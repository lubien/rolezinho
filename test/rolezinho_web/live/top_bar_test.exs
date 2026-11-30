defmodule RolezinhoWeb.TopBarTest do
  @moduledoc """
  The top bar in `Layouts.app`: the screen's breadcrumb on the left, the
  account on the right. Visitors land on an event or group page straight from
  a chat link, so the way to sign in has to be there — and has to bring them
  back to that page.
  """
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Accounts

  defp create_event(overrides \\ %{}) do
    {:ok, event} =
      Rolezinho.Events.create(
        Map.merge(
          %{
            "title" => "Vôlei",
            "slug" => "volei-bar-#{System.unique_integer([:positive])}",
            "description" => "End: Praia",
            "main_size" => "4",
            "wait_size" => "0"
          },
          overrides
        ),
        admin?: true
      )

    event
  end

  defp create_group(overrides) do
    {:ok, group} =
      Rolezinho.Groups.create(
        Map.merge(
          %{
            "name" => "Pelada do Bairro",
            "slug" => "pelada-#{System.unique_integer([:positive])}",
            "visibility" => "public"
          },
          overrides
        )
      )

    group
  end

  defp sign_in(conn, attrs) do
    {:ok, user} =
      Accounts.find_or_create_by_github(
        Map.merge(
          %{"github_id" => System.unique_integer([:positive]), "github_login" => "some-dev"},
          attrs
        )
      )

    conn
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_session(:current_user_id, user.id)
  end

  describe "anonymous visitor" do
    test "on an event page, sign-in returns to that event", %{conn: conn} do
      event = create_event()
      {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}")

      href = ~p"/entrar?#{[return_to: "/r/#{event.slug}"]}"
      assert has_element?(view, ~s(#account-sign-in-link[href="#{href}"]))
      assert has_element?(view, ~s(#account-me-link[href="/me"]))
    end

    test "keeps the query string in return_to", %{conn: conn} do
      event = create_event()
      {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}?#{[via: "zap"]}")

      href = ~p"/entrar?#{[return_to: "/r/#{event.slug}?via=zap"]}"
      assert has_element?(view, ~s(#account-sign-in-link[href="#{href}"]))
    end

    test "a locked group page offers sign-in without leaking the group", %{conn: conn} do
      {:ok, group} =
        Rolezinho.Groups.create(%{
          "name" => "Segredo do Vôlei",
          "slug" => "trancado-#{System.unique_integer([:positive])}",
          "password" => "senha123",
          "visibility" => "public"
        })

      {:ok, view, html} = live(conn, ~p"/g/#{group.slug}")

      href = ~p"/entrar?#{[return_to: "/g/#{group.slug}"]}"
      assert has_element?(view, ~s(#account-sign-in-link[href="#{href}"]))
      refute html =~ "Segredo do Vôlei"
    end

    test "is absent on the sign-in screens themselves", %{conn: conn} do
      for path <- [~p"/entrar", ~p"/entrar/esqueci"] do
        {:ok, view, _html} = live(conn, path)
        refute has_element?(view, "#top-bar")
      end
    end
  end

  describe "signed-in visitor" do
    test "sees their avatar linking to /me instead of sign-in", %{conn: conn} do
      conn = sign_in(conn, %{"avatar_url" => "https://example.com/dev.png"})
      event = create_event()
      {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}")

      assert has_element?(
               view,
               ~s(#account-me-link[href="/me"] img[src="https://example.com/dev.png"])
             )

      refute has_element?(view, "#account-sign-in-link")
    end

    test "without an avatar, falls back to the user icon", %{conn: conn} do
      conn = sign_in(conn, %{})
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#account-me-link span.tabler-user-circle")
    end
  end

  describe "breadcrumb" do
    test "an event's way back sits in the top bar", %{conn: conn} do
      event = create_event()
      {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}")

      assert has_element?(view, ~s(#top-bar #top-bar-crumb a#crumb-back[href="/"]))
      assert has_element?(view, "#top-bar-crumb", "/r/#{event.slug}")
      refute has_element?(view, "#event-status-badges")
    end

    test "an event's status badges stay in the page header", %{conn: conn} do
      event = create_event(%{"hidden" => "true"})
      {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}")

      assert has_element?(view, "#event-status-badges", "Oculto")
      refute has_element?(view, "#top-bar-crumb", "Oculto")
    end

    test "an open group's way back sits in the top bar", %{conn: conn} do
      group = create_group(%{})
      {:ok, view, _html} = live(conn, ~p"/g/#{group.slug}")

      assert has_element?(view, ~s(#top-bar #top-bar-crumb a#crumb-back[href="/"]))
      assert has_element?(view, "#top-bar-crumb", "/g/#{group.slug}")
    end

    test "a locked group renders no breadcrumb", %{conn: conn} do
      group = create_group(%{"password" => "senha123"})
      {:ok, view, _html} = live(conn, ~p"/g/#{group.slug}")

      refute has_element?(view, "#top-bar-crumb")
    end

    test "screens without a breadcrumb keep only the account side", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#top-bar #account-sign-in-link")
      refute has_element?(view, "#top-bar-crumb")
    end
  end
end
