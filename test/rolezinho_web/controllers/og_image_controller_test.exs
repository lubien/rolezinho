defmodule RolezinhoWeb.OgImageControllerTest do
  use RolezinhoWeb.ConnCase, async: false

  alias Rolezinho.Events
  alias Rolezinho.Groups

  defp create_event(slug) do
    {:ok, event} =
      Events.create(%{"title" => "Vôlei", "slug" => slug, "main_size" => "3", "wait_size" => "0"})

    event
  end

  test "serves a cacheable PNG to an image-only crawler", %{conn: conn} do
    create_event("volei")

    conn = conn |> put_req_header("accept", "image/*") |> get("/r/volei/og.png?v=1-123")

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["image/png"]
    assert get_resp_header(conn, "cache-control") == ["public, max-age=300"]
    assert get_resp_header(conn, "set-cookie") == []
    assert <<0x89, "PNG", _rest::binary>> = conn.resp_body
  end

  test "serves the generic card for an unknown slug", %{conn: conn} do
    conn = get(conn, "/r/nada/og.png")

    assert conn.status == 200
    assert <<0x89, "PNG", _rest::binary>> = conn.resp_body
  end

  test "serves the generic card for an event in a locked group", %{conn: conn} do
    {:ok, group} = Groups.create(%{"name" => "Time", "slug" => "time", "password" => "grupo"})
    {:ok, _event} = Events.set_group(create_event("trancado"), group.id)
    {:ok, generic} = RolezinhoWeb.OgImage.render_png(:generic)

    conn = get(conn, "/r/trancado/og.png")

    assert conn.resp_body == generic
  end
end
