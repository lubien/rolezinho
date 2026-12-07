defmodule RolezinhoWeb.HomeHideTest do
  @moduledoc """
  A signed-in viewer can collapse their own rolês into the "ocultos"
  section at the bottom of the home page. Cosmetic only, stored per
  account, and hidden rolês start unchecked in the Multi share sheet.
  """
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Accounts
  alias Rolezinho.Events

  defp create_user(login) do
    {:ok, user} =
      Accounts.find_or_create_by_github(%{
        "github_id" => System.unique_integer([:positive]),
        "github_login" => login
      })

    user
  end

  defp signed_in(conn, user) do
    conn
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_session(:current_user_id, user.id)
  end

  defp create_event(user, overrides) do
    defaults = %{
      "title" => "Rolê",
      "slug" => "hh-#{System.unique_integer([:positive])}",
      "main_size" => "3",
      "wait_size" => "0"
    }

    {:ok, event} =
      Events.create(Map.merge(defaults, overrides),
        admin?: false,
        created_by_user_id: user && user.id
      )

    event
  end

  defp share_text(view) do
    view
    |> element("#multi-share-copy-btn")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.attribute("data-text")
    |> List.first()
  end

  describe "hiding a rolê" do
    test "moves it under the collapsed separator and back", %{conn: conn} do
      owner = create_user("hh-owner")
      volei = create_event(owner, %{"title" => "Vôlei"})
      _churras = create_event(owner, %{"title" => "Churras"})

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

      assert has_element?(view, "#event-list #home-event-#{volei.id}")
      refute has_element?(view, "#home-hidden")

      view |> element("#home-hide-btn-#{volei.id}") |> render_click()

      refute has_element?(view, "#event-list #home-event-#{volei.id}")
      assert view |> element("#home-hidden-toggle") |> render() =~ "E mais 1 rolezinho oculto"
      refute has_element?(view, "#hidden-event-list")

      view |> element("#home-hidden-toggle") |> render_click()
      assert has_element?(view, "#hidden-event-list #home-hidden-event-#{volei.id}")

      view |> element("#home-hide-btn-#{volei.id}") |> render_click()

      assert has_element?(view, "#event-list #home-event-#{volei.id}")
      refute has_element?(view, "#home-hidden")
    end

    test "persists for the account across visits", %{conn: conn} do
      owner = create_user("hh-persist")
      volei = create_event(owner, %{"title" => "Vôlei"})
      karaoke = create_event(owner, %{"title" => "Karaokê"})
      {:ok, _} = Accounts.hide_home_event(owner.id, volei.id)
      {:ok, _} = Accounts.hide_home_event(owner.id, karaoke.id)

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

      refute has_element?(view, "#event-list #home-event-#{volei.id}")
      assert view |> element("#home-hidden-toggle") |> render() =~ "E mais 2 rolezinhos ocultos"
    end

    test "anonymous visitors get no hide control", %{conn: conn} do
      event = create_event(nil, %{"title" => "Na fila"})
      {:ok, _, _} = Events.add_party(event, "Eu", 1, participant_id: "tok-me")

      conn =
        conn
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_session(:participants, %{event.slug => "tok-me"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#home-event-#{event.id}")
      refute has_element?(view, "#home-hide-btn-#{event.id}")
    end

    test "a rolê the viewer has no part in can't be hidden", %{conn: conn} do
      viewer = create_user("hh-viewer")
      other = create_user("hh-other")
      public = create_event(other, %{"title" => "Público"})

      {:ok, view, _html} = live(signed_in(conn, viewer), ~p"/")

      refute has_element?(view, "#home-hide-btn-#{public.id}")

      render_hook(view, "toggle_home_hidden", %{"id" => to_string(public.id)})

      assert has_element?(view, "#event-list #home-event-#{public.id}")
      assert Accounts.list_home_hidden_event_ids(viewer.id) == MapSet.new()
    end

    test "a stale hidden row never hides a rolê the viewer is no longer part of",
         %{conn: conn} do
      viewer = create_user("hh-stale")
      other = create_user("hh-stale-owner")
      public = create_event(other, %{"title" => "Público"})
      {:ok, _} = Accounts.hide_home_event(viewer.id, public.id)

      {:ok, view, _html} = live(signed_in(conn, viewer), ~p"/")

      assert has_element?(view, "#event-list #home-event-#{public.id}")
      refute has_element?(view, "#home-hidden")
    end
  end

  describe "Multi share" do
    test "hidden rolês are listed but start unchecked", %{conn: conn} do
      owner = create_user("hh-share")
      _volei = create_event(owner, %{"title" => "Vôlei", "slug" => "hh-volei"})
      churras = create_event(owner, %{"title" => "Churras", "slug" => "hh-churras"})
      {:ok, _} = Accounts.hide_home_event(owner.id, churras.id)

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

      assert has_element?(view, "#multi-share-event-#{churras.id}")
      refute has_element?(view, "#multi-share-event-#{churras.id}[checked]")
      assert share_text(view) =~ "/r/hh-volei"
      refute share_text(view) =~ "/r/hh-churras"
    end

    test "hiding unchecks, showing again re-checks", %{conn: conn} do
      owner = create_user("hh-share-toggle")
      volei = create_event(owner, %{"title" => "Vôlei", "slug" => "hh-toggle"})

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")
      assert share_text(view) =~ "/r/hh-toggle"

      view |> element("#home-hide-btn-#{volei.id}") |> render_click()
      refute share_text(view) =~ "/r/hh-toggle"

      view |> element("#home-hidden-toggle") |> render_click()
      view |> element("#home-hide-btn-#{volei.id}") |> render_click()
      assert share_text(view) =~ "/r/hh-toggle"
    end

    test "a hidden rolê can still be ticked by hand", %{conn: conn} do
      owner = create_user("hh-share-manual")
      volei = create_event(owner, %{"title" => "Vôlei", "slug" => "hh-manual"})
      {:ok, _} = Accounts.hide_home_event(owner.id, volei.id)

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")
      view |> element("#multi-share-event-#{volei.id}") |> render_click()

      assert share_text(view) =~ "/r/hh-manual"
    end
  end
end
