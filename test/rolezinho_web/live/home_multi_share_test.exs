defmodule RolezinhoWeb.HomeMultiShareTest do
  @moduledoc """
  The home page "multi share" sheet: the viewer picks some of the non-done
  rolezinhos they have a part in — organizing, on a list, or owing — and gets
  one message to paste into a group chat.
  """
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Accounts
  alias Rolezinho.Events
  alias Rolezinho.Groups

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
      "slug" => "e-#{System.unique_integer([:positive])}",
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

  test "the share button is absent for anonymous visitors", %{conn: conn} do
    create_event(nil, %{"slug" => "ms-public"})

    {:ok, view, _html} = live(conn, ~p"/")

    refute has_element?(view, "#multi-share-btn")
    refute has_element?(view, "#multi-share-sheet")
  end

  test "the share button is absent for a user with no part in any rolê", %{conn: conn} do
    user = create_user("ms-nobody")

    {:ok, view, _html} = live(signed_in(conn, user), ~p"/")

    refute has_element?(view, "#multi-share-btn")
  end

  test "lists the owner's events, all selected, and builds the message", %{conn: conn} do
    owner = create_user("ms-owner-2")
    volei = create_event(owner, %{"title" => "Vôlei", "slug" => "ms-volei"})
    churras = create_event(owner, %{"title" => "Churras", "slug" => "ms-churras"})

    {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

    assert has_element?(view, "#multi-share-btn")
    assert has_element?(view, "#multi-share-event-#{volei.id}[checked]")
    assert has_element?(view, "#multi-share-event-#{churras.id}[checked]")

    text = share_text(view)
    assert text =~ "Rolezinhos ativos"
    assert text =~ "* Vôlei (0 de 3 vagas): "
    assert text =~ "/r/ms-volei"
    assert text =~ "* Churras (0 de 3 vagas): "
  end

  test "unchecking an event drops it from the message", %{conn: conn} do
    owner = create_user("ms-owner-3")
    volei = create_event(owner, %{"title" => "Vôlei", "slug" => "ms-volei-3"})
    create_event(owner, %{"title" => "Churras", "slug" => "ms-churras-3"})

    {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

    view |> element("#multi-share-event-#{volei.id}") |> render_click()

    refute has_element?(view, "#multi-share-event-#{volei.id}[checked]")
    refute share_text(view) =~ "Vôlei"
    assert share_text(view) =~ "Churras"
  end

  test "a forged id for someone else's event is ignored", %{conn: conn} do
    owner = create_user("ms-owner-4")
    other = create_user("ms-other-4")
    create_event(owner, %{"title" => "Meu", "slug" => "ms-mine-4"})
    theirs = create_event(other, %{"title" => "Alheio", "slug" => "ms-theirs-4"})

    {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

    render_hook(view, "multi_share_toggle", %{"id" => Integer.to_string(theirs.id)})
    render_hook(view, "multi_share_toggle", %{"id" => "not-a-number"})

    refute share_text(view) =~ "Alheio"
  end

  test "the password toggle adds passwords only when checked", %{conn: conn} do
    owner = create_user("ms-owner-5")
    locked = create_event(owner, %{"title" => "Trancado", "slug" => "ms-locked"})
    {:ok, _} = Events.update_password(locked, "fofoca")

    {:ok, view, html} = live(signed_in(conn, owner), ~p"/")

    refute html =~ "fofoca"

    view |> element("#multi-share-password-toggle") |> render_click()
    assert share_text(view) =~ "/r/ms-locked Senha: fofoca"

    view |> element("#multi-share-password-toggle") |> render_click()
    refute share_text(view) =~ "fofoca"
  end

  test "the password toggle is absent when no owned event has a password", %{conn: conn} do
    owner = create_user("ms-owner-6")
    create_event(owner, %{"slug" => "ms-open-6"})

    {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

    refute has_element?(view, "#multi-share-password-toggle")
  end

  describe "rolês the viewer participates in" do
    test "a signed-in user shares the ones they joined, not the ones they didn't",
         %{conn: conn} do
      user = create_user("ms-joiner-1")
      organizer = create_user("ms-org-1")
      joined = create_event(organizer, %{"title" => "Fui", "slug" => "ms-joined-1"})
      create_event(organizer, %{"title" => "Nem fui", "slug" => "ms-not-joined-1"})

      {:ok, _} = Events.add_to_main(joined, "Alice", participant_id: "tok", user_id: user.id)

      {:ok, view, _html} = live(signed_in(conn, user), ~p"/")

      assert has_element?(view, "#multi-share-event-#{joined.id}[checked]")
      assert share_text(view) =~ "/r/ms-joined-1"
      refute share_text(view) =~ "Nem fui"
    end

    test "an anonymous visitor shares what they joined from this browser", %{conn: conn} do
      event = create_event(nil, %{"title" => "Na fila", "slug" => "ms-device-1"})
      {:ok, _, _} = Events.add_party(event, "Eu", 1, participant_id: "tok-me")

      conn =
        conn
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_session(:participants, %{event.slug => "tok-me"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#multi-share-btn")
      assert has_element?(view, "#multi-share-event-#{event.id}[checked]")
      assert share_text(view) =~ "/r/ms-device-1"
    end

    test "a participant can include the event's password", %{conn: conn} do
      user = create_user("ms-joiner-2")
      organizer = create_user("ms-org-2")
      event = create_event(organizer, %{"title" => "Trancado", "slug" => "ms-locked-joined"})
      {:ok, event} = Events.update_password(event, "fofoca")
      {:ok, _} = Events.add_to_main(event, "Alice", participant_id: "tok", user_id: user.id)

      {:ok, view, _html} = live(signed_in(conn, user), ~p"/")

      view |> element("#multi-share-password-toggle") |> render_click()
      assert share_text(view) =~ "/r/ms-locked-joined Senha: fofoca"
    end

    test "a rolê inside a locked group stays out of the sheet", %{conn: conn} do
      user = create_user("ms-joiner-3")

      {:ok, group} =
        Groups.create(%{
          "name" => "Grupo Trancado",
          "slug" => "ms-g-#{System.unique_integer([:positive])}",
          "password" => "segredo"
        })

      {:ok, event} =
        Events.create(
          %{
            "title" => "Escondido no grupo",
            "slug" => "ms-in-locked-group",
            "main_size" => "3",
            "wait_size" => "0"
          },
          admin?: true,
          group_id: group.id
        )

      {:ok, _} = Events.add_to_main(event, "Alice", participant_id: "tok", user_id: user.id)

      {:ok, view, html} = live(signed_in(conn, user), ~p"/")

      refute has_element?(view, "#multi-share-btn")
      refute html =~ "Escondido no grupo"
    end
  end

  defp image_days(view) do
    view
    |> element("#multi-share-image")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.attribute("data-image")
    |> List.first()
    |> Jason.decode!()
  end

  describe "image mode" do
    test "is off by default and swaps the text preview for the image", %{conn: conn} do
      owner = create_user("ms-owner-img-1")
      create_event(owner, %{"title" => "Vôlei", "slug" => "ms-img-volei"})

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")

      refute has_element?(view, "#multi-share-image")
      assert has_element?(view, "#multi-share-copy-btn")

      view |> element("#multi-share-image-toggle") |> render_click()

      assert has_element?(view, "#multi-share-image-toggle[checked]")
      assert has_element?(view, "#multi-share-image canvas")
      assert has_element?(view, "#multi-share-image-share-btn")
      assert has_element?(view, "#multi-share-image-download-btn")
      refute has_element?(view, "#multi-share-copy-btn")

      assert [%{"date" => nil, "rows" => [%{"title" => "Vôlei", "count" => 0, "total" => 3}]}] =
               image_days(view)
    end

    test "follows the selection", %{conn: conn} do
      owner = create_user("ms-owner-img-2")
      volei = create_event(owner, %{"title" => "Vôlei", "slug" => "ms-img-volei-2"})
      create_event(owner, %{"title" => "Churras", "slug" => "ms-img-churras-2"})

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")
      view |> element("#multi-share-image-toggle") |> render_click()
      view |> element("#multi-share-event-#{volei.id}") |> render_click()

      assert [%{"rows" => [%{"title" => "Churras"}]}] = image_days(view)
    end

    test "never carries a password, even with the password toggle on", %{conn: conn} do
      owner = create_user("ms-owner-img-3")
      locked = create_event(owner, %{"title" => "Trancado", "slug" => "ms-img-locked"})
      {:ok, _} = Events.update_password(locked, "fofoca")

      {:ok, view, _html} = live(signed_in(conn, owner), ~p"/")
      view |> element("#multi-share-password-toggle") |> render_click()
      view |> element("#multi-share-image-toggle") |> render_click()

      refute has_element?(view, "#multi-share-password-toggle")
      refute render(view) =~ "fofoca"
    end
  end
end
