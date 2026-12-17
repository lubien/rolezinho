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

  describe "GET /r/:slug.jpg, wrong-password budget" do
    setup do
      {:ok, _event} = Events.update_password(create_event("palpite"), "segredo")

      %{
        ip:
          "2001:db8::#{System.unique_integer([:positive]) |> rem(0xFFFF) |> Integer.to_string(16)}"
      }
    end

    defp from_ip(ip), do: put_req_header(build_conn(), "fly-client-ip", ip)

    test "throttles an IP after 20 wrong passwords, even for the right one", %{ip: ip} do
      for _ <- 1..20,
          do: assert_jpeg(get(from_ip(ip), "/r/palpite.jpg?password=x"), 401, "no-store")

      conn = get(from_ip(ip), "/r/palpite.jpg?password=segredo")

      assert_jpeg(conn, 429, "no-store")
      assert conn.resp_body == locked_card()
      assert [retry_after] = get_resp_header(conn, "retry-after")
      assert String.to_integer(retry_after) > 0

      assert_jpeg(
        get(from_ip("198.51.100.7"), "/r/palpite.jpg?password=segredo"),
        200,
        "private, no-store"
      )
    end

    test "neither a missing password nor a right one spends the budget", %{ip: ip} do
      for _ <- 1..25 do
        assert_jpeg(get(from_ip(ip), "/r/palpite.jpg"), 401, "no-store")
        assert_jpeg(get(from_ip(ip), "/r/palpite.jpg?password=segredo"), 200, "private, no-store")
      end
    end
  end
end
