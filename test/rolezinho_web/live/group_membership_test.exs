defmodule RolezinhoWeb.GroupMembershipTest do
  @moduledoc """
  The group page marks the viewer's own rolês the same way the home does
  (blue border + pill), for a device that joined and for a signed-in user.
  """
  use RolezinhoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Rolezinho.Events
  alias Rolezinho.Groups

  defp create_group(attrs \\ %{}) do
    {:ok, group} =
      Groups.create(
        Map.merge(
          %{"name" => "Turma do Vôlei", "slug" => "gm-#{System.unique_integer([:positive])}"},
          attrs
        )
      )

    group
  end

  defp create_event(group, slug) do
    {:ok, event} =
      Events.create(
        %{"title" => "Rolê", "slug" => slug, "main_size" => "3", "wait_size" => "2"},
        admin?: true,
        group_id: group.id
      )

    event
  end

  defp create_user do
    {:ok, user} =
      Rolezinho.Accounts.find_or_create_by_github(%{
        "github_id" => System.unique_integer([:positive]),
        "github_login" => "gm-user-#{System.unique_integer([:positive])}"
      })

    user
  end

  defp card(slug), do: ~s(a[href="/r/#{slug}"])

  test "a rolê I joined on this device says Participando", %{conn: conn} do
    group = create_group()
    event = create_event(group, "gm-device")
    create_event(group, "gm-device-other")
    {:ok, _, _} = Events.add_party(event, "Eu", 1, participant_id: "tok-me")

    conn =
      conn
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_session(:participants, %{event.slug => "tok-me"})

    {:ok, view, _html} = live(conn, ~p"/g/#{group.slug}")

    assert has_element?(view, card("gm-device") <> ".border-info", "Participando")
    refute has_element?(view, card("gm-device-other") <> ".border-info")
  end

  test "an anonymous visitor without the device token sees no marker", %{conn: conn} do
    group = create_group()
    event = create_event(group, "gm-anon")
    {:ok, _, _} = Events.add_party(event, "Eu", 1, participant_id: "tok-me")

    {:ok, view, _html} = live(conn, ~p"/g/#{group.slug}")

    assert has_element?(view, card("gm-anon"))
    refute has_element?(view, card("gm-anon") <> ".border-info")
  end

  test "a rolê I joined while signed in says Participando on any device", %{conn: conn} do
    user = create_user()
    group = create_group()
    event = create_event(group, "gm-user")
    {:ok, _, _} = Events.add_party(event, "Eu", 1, user_id: user.id)

    conn =
      conn
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_session(:current_user_id, user.id)

    {:ok, view, _html} = live(conn, ~p"/g/#{group.slug}")

    assert has_element?(view, card("gm-user") <> ".border-info", "Participando")
  end
end
