defmodule RolezinhoWeb.EventImageControllerTest do
  use RolezinhoWeb.ConnCase, async: true

  alias Rolezinho.Events
  alias Rolezinho.Groups
  alias RolezinhoWeb.EventShareImage

  defp create_event(slug) do
    {:ok, event} =
      Events.create(%{"title" => "Vôlei", "slug" => slug, "main_size" => "3", "wait_size" => "0"})

    event
  end

  defp locked_card do
    {:ok, jpeg} = EventShareImage.render_locked_jpeg()
    jpeg
  end

  defp assert_jpeg(conn, status, cache_control) do
    assert conn.status == status
    assert get_resp_header(conn, "content-type") == ["image/jpeg"]
    assert get_resp_header(conn, "cache-control") == [cache_control]
    assert get_resp_header(conn, "set-cookie") == []
    assert <<0xFF, 0xD8, 0xFF, _rest::binary>> = conn.resp_body
  end

  describe "GET /r/:slug.jpg" do
    test "serves an open event's lineup to an image-only client", %{conn: conn} do
      create_event("volei")

      conn = conn |> put_req_header("accept", "image/*") |> get("/r/volei.jpg")

      assert_jpeg(conn, 200, "public, max-age=300")
      refute conn.resp_body == locked_card()
    end

    test "answers 404 for an unknown slug", %{conn: conn} do
      assert conn |> get("/r/nada.jpg") |> response(404)
    end

    test "an event password opens the image only with ?password=", %{conn: conn} do
      {:ok, _event} = Events.update_password(create_event("fechado"), "segredo")

      missing = get(conn, "/r/fechado.jpg")
      assert_jpeg(missing, 401, "no-store")
      assert missing.resp_body == locked_card()

      wrong = get(build_conn(), "/r/fechado.jpg?password=errada")
      assert_jpeg(wrong, 401, "no-store")
      assert wrong.resp_body == locked_card()

      right = get(build_conn(), "/r/fechado.jpg?password=segredo")
      assert_jpeg(right, 200, "private, no-store")
      refute right.resp_body == locked_card()
    end

    test "an event in a locked group needs the group password, which cascades", %{conn: conn} do
      {:ok, group} = Groups.create(%{"name" => "Time", "slug" => "time", "password" => "grupo"})
      event = create_event("trancado")
      {:ok, event} = Events.set_group(event, group.id)
      {:ok, _event} = Events.update_password(event, "evento")

      assert_jpeg(get(conn, "/r/trancado.jpg"), 401, "no-store")
      assert_jpeg(get(build_conn(), "/r/trancado.jpg?password=evento"), 401, "no-store")
      assert_jpeg(get(build_conn(), "/r/trancado.jpg?password=grupo"), 200, "private, no-store")
    end

    test "a session unlock does not open the image", %{conn: conn} do
      {:ok, _event} = Events.update_password(create_event("sessao"), "segredo")

      conn =
        conn
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_session(:unlocked_events, MapSet.new(["sessao"]))
        |> get("/r/sessao.jpg")

      assert_jpeg(conn, 401, "no-store")
    end
  end
end
