defmodule RolezinhoWeb.EventMapsTest do
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Events

  defp create_event(address, password \\ "") do
    {:ok, event} =
      Events.create(%{
        "title" => "Vôlei",
        "slug" => "event-maps",
        "main_size" => "4",
        "local" => address,
        "password" => password
      })

    event
  end

  test "encodes only the visible address and copies the original", %{conn: conn} do
    address = "Praça A&B + São João #2?x=1/2"
    event = create_event(address)
    {:ok, view, _} = live(conn, ~p"/r/#{event.slug}?#{[token: "private"]}")

    assert has_element?(view, "#event-maps-btn[aria-controls=event-maps]")
    assert has_element?(view, ~s(#event-maps-copy[data-text="#{address}"]))

    for {id, base} <- [
          {"google", "https://www.google.com/maps/search/?api=1&query="},
          {"waze", "https://www.waze.com/ul?q="},
          {"apple", "https://maps.apple.com/?q="}
        ] do
      href = base <> "Pra%C3%A7a%20A%26B%20%2B%20S%C3%A3o%20Jo%C3%A3o%20%232%3Fx%3D1%2F2"

      assert has_element?(
               view,
               ~s(#event-maps-#{id}[href="#{href}"][rel~="noreferrer"][target="_blank"])
             )
    end
  end

  test "no maps without an address", %{conn: conn} do
    event = create_event("  ")
    {:ok, view, _} = live(conn, ~p"/r/#{event.slug}")
    refute has_element?(view, "#event-maps-btn, #event-maps")
  end

  test "the sheet and button follow the event gate", %{conn: conn} do
    event = create_event("Arena", "segredo")
    {:ok, locked, _} = live(conn, ~p"/r/#{event.slug}")

    refute has_element?(
             locked,
             "#event-maps-btn, #event-maps, [data-text='Arena'], a[href*='Arena']"
           )

    conn = Plug.Test.init_test_session(conn, unlocked_events: MapSet.new([event.slug]))
    {:ok, unlocked, _} = live(conn, ~p"/r/#{event.slug}")
    assert has_element?(unlocked, "#event-maps-btn")
    assert has_element?(unlocked, "#event-maps-copy[data-text='Arena']")
  end
end
