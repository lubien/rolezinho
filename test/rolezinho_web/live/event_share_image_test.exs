defmodule RolezinhoWeb.EventShareImageTest do
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Events
  alias Rolezinho.Groups

  defp create_event(attrs, opts \\ []) do
    defaults = %{
      "title" => "Vôlei",
      "slug" => "share-img",
      "description" => "",
      "local" => "Arena",
      "date" => "",
      "time" => "",
      "main_size" => "3",
      "wait_size" => "0",
      "password" => ""
    }

    {:ok, event} = Events.create(Map.merge(defaults, attrs), opts)
    event
  end

  defp unlocked_conn(conn, slug) do
    conn
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_session(:unlocked_events, MapSet.new([slug]))
  end

  defp image_data(view) do
    view
    |> element("#share-image")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.attribute("data-image")
    |> List.first()
    |> Jason.decode!()
  end

  test "is off by default and swaps the text preview for the image", %{conn: conn} do
    event = create_event(%{})
    {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}")

    refute has_element?(view, "#share-image")
    assert has_element?(view, "#copy-btn")

    view |> element("#share-image-toggle") |> render_click()

    assert has_element?(view, "#share-image-toggle[checked]")
    assert has_element?(view, "#share-image[data-kind=event] canvas")
    assert has_element?(view, "#share-image-share-btn[data-share-image-action=caption]")
    assert has_element?(view, "#share-image-only-btn[data-share-image-action=share]")
    assert has_element?(view, "#share-image-status[role=status]")
    assert has_element?(view, "#share-image-download-btn")
    refute has_element?(view, "#copy-btn")
    assert %{"slug" => "share-img", "title" => "Vôlei", "place" => "Arena"} = image_data(view)
  end

  test "is not offered on a locked event, and a forged toggle does nothing", %{conn: conn} do
    event = create_event(%{"password" => "segredo"})
    {:ok, view, _html} = live(conn, ~p"/r/#{event.slug}")

    refute has_element?(view, "#share-image-toggle")

    render_click(view, "toggle_share_image", %{})

    refute has_element?(view, "#share-image")
  end

  test "on an unlocked protected event, leaves out the place and the password", %{conn: conn} do
    event = create_event(%{"password" => "segredo"})

    {:ok, view, _html} =
      live(unlocked_conn(conn, event.slug), ~p"/r/#{event.slug}?#{[token: "private"]}")

    view |> element("#share-password-toggle") |> render_click()

    view |> element("#share-image-toggle") |> render_click()

    url = RolezinhoWeb.Endpoint.url() <> "/r/" <> event.slug
    assert has_element?(view, ~s(#share-image[data-link="#{url}"]))
    assert has_element?(view, ~s(#share-image-copy-btn[data-text="#{url}"]))
    data = image_data(view)
    assert data["place"] == nil
    refute Jason.encode!(data) =~ "segredo"
  end

  test "an unlocked group grants maps access but its private details stay out of the photo", %{
    conn: conn
  } do
    {:ok, group} =
      Groups.create(%{
        "name" => "Turma",
        "slug" => "turma",
        "password" => "segredo",
        "visibility" => "public"
      })

    event = create_event(%{}, group_id: group.id)
    {:ok, event} = Events.add_to_main(event, "Ana Silva")
    conn = Plug.Test.init_test_session(conn, unlocked_groups: MapSet.new([group.slug]))
    {:ok, view, _} = live(conn, ~p"/r/#{event.slug}")

    assert has_element?(view, "#event-maps-copy[data-text='Arena']")
    view |> element("#share-image-toggle") |> render_click()
    assert %{"place" => nil, "main" => [%{"name" => "Ana"} | _]} = image_data(view)
  end
end
