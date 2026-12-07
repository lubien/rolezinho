defmodule RolezinhoWeb.EventShareImageTest do
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Events

  defp create_event(attrs) do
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

    {:ok, event} = Events.create(Map.merge(defaults, attrs))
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
    assert has_element?(view, "#share-image-share-btn")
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
    {:ok, view, _html} = live(unlocked_conn(conn, event.slug), ~p"/r/#{event.slug}")

    view |> element("#share-image-toggle") |> render_click()

    data = image_data(view)
    assert data["place"] == nil
    refute Jason.encode!(data) =~ "segredo"
  end
end
