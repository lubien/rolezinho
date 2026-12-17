defmodule RolezinhoWeb.EventImageController do
  @moduledoc """
  Serves an event's lineup image (`RolezinhoWeb.EventShareImage`) at
  `/r/<slug>.jpg`.

  The URL is meant to be pasted anywhere, so the gate reads only the
  `?password=` query param, never the session: the same URL answers the same
  image for whoever opens it.

    * an event in a password-protected group needs the **group** password,
      which also opens the event's own password (the group unlock cascades);
    * otherwise an event with its own password needs that password;
    * a missing or wrong password gets 401 and a small card that says
      nothing about the event.

  An open event's image is cacheable publicly; an image opened with a
  password is never stored by a shared cache.
  """

  use RolezinhoWeb, :controller

  alias Rolezinho.Event
  alias Rolezinho.Events
  alias Rolezinho.EventShare
  alias Rolezinho.Group
  alias Rolezinho.Groups
  alias RolezinhoWeb.EventShareImage

  def show(conn, %{"slug" => slug} = params) do
    case Events.find(slug, visibility: :public) do
      %Event{} = event ->
        event
        |> access(group_of(event), params["password"])
        |> respond(conn, event)

      nil ->
        conn
        |> put_status(:not_found)
        |> text("Rolezinho não encontrado.")
    end
  end

  defp respond(:locked, conn, _event) do
    {:ok, jpeg} = EventShareImage.render_locked_jpeg()
    send_jpeg(conn, 401, "no-store", jpeg)
  end

  defp respond(access, conn, event) do
    {:ok, jpeg} = event |> EventShare.to_image() |> EventShareImage.render_jpeg()
    send_jpeg(conn, 200, cache_control(access), jpeg)
  end

  defp cache_control(:open), do: "public, max-age=300"
  defp cache_control(:unlocked), do: "private, no-store"

  defp send_jpeg(conn, status, cache_control, jpeg) do
    conn
    |> put_resp_content_type("image/jpeg", nil)
    |> put_resp_header("cache-control", cache_control)
    |> send_resp(status, jpeg)
  end

  defp group_of(%Event{group_id: nil}), do: nil
  defp group_of(%Event{group_id: group_id}), do: Groups.get(group_id)

  # Same order as the other surfaces (SECURITY.md section 3): a locked group
  # decides on its own, then the event's own password.
  defp access(%Event{} = event, group, password) do
    cond do
      group_protected?(group) ->
        if Groups.check_password(group, password), do: :unlocked, else: :locked

      not Event.password_protected?(event) ->
        :open

      Events.check_password(event, password) ->
        :unlocked

      true ->
        :locked
    end
  end

  defp group_protected?(%Group{} = group), do: Group.password_protected?(group)
  defp group_protected?(nil), do: false
end
