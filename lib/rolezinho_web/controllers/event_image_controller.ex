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
      nothing about the event;
    * after too many wrong passwords from one IP, every gated image answers
      429 with the same card until the window passes
      (`Rolezinho.Events.PasswordGuessLimiter`).

  An open event's image is cacheable publicly; an image opened with a
  password is never stored by a shared cache.
  """

  use RolezinhoWeb, :controller

  alias Rolezinho.Event
  alias Rolezinho.Events
  alias Rolezinho.EventShare
  alias Rolezinho.Events.PasswordGuessLimiter
  alias Rolezinho.Group
  alias Rolezinho.Groups
  alias RolezinhoWeb.EventShareImage

  def show(conn, %{"slug" => slug} = params) do
    case Events.find(slug, visibility: :public) do
      %Event{} = event ->
        group = group_of(event)

        if gated?(event, group),
          do: gated(conn, event, group, params["password"]),
          else: send_lineup(conn, event, "public, max-age=300")

      nil ->
        conn
        |> put_status(:not_found)
        |> text("Rolezinho não encontrado.")
    end
  end

  # Only a wrong password that was actually sent counts as a guess; opening
  # the URL without one is not an attempt.
  defp gated(conn, event, group, password) do
    ip = client_ip(conn)

    case PasswordGuessLimiter.check(ip) do
      :ok ->
        cond do
          password_matches?(event, group, password) ->
            send_lineup(conn, event, "private, no-store")

          is_binary(password) ->
            :ok = PasswordGuessLimiter.record_failure(ip)
            send_locked(conn, 401)

          true ->
            send_locked(conn, 401)
        end

      {:error, :rate_limited, retry_after} ->
        conn
        |> put_resp_header("retry-after", Integer.to_string(retry_after))
        |> send_locked(429)
    end
  end

  defp send_lineup(conn, event, cache_control) do
    {:ok, jpeg} = event |> EventShare.to_image() |> EventShareImage.render_jpeg()
    send_jpeg(conn, 200, cache_control, jpeg)
  end

  defp send_locked(conn, status) do
    {:ok, jpeg} = EventShareImage.render_locked_jpeg()
    send_jpeg(conn, status, "no-store", jpeg)
  end

  defp send_jpeg(conn, status, cache_control, jpeg) do
    conn
    |> put_resp_content_type("image/jpeg", nil)
    |> put_resp_header("cache-control", cache_control)
    |> send_resp(status, jpeg)
  end

  defp group_of(%Event{group_id: nil}), do: nil
  defp group_of(%Event{group_id: group_id}), do: Groups.get(group_id)

  # Same order as the other surfaces (SECURITY.md section 3): a locked group
  # decides on its own, and its password also opens the event's.
  defp gated?(event, group), do: group_protected?(group) or Event.password_protected?(event)

  defp password_matches?(event, group, password) do
    if group_protected?(group),
      do: Groups.check_password(group, password),
      else: Events.check_password(event, password)
  end

  defp group_protected?(%Group{} = group), do: Group.password_protected?(group)
  defp group_protected?(nil), do: false

  # Fly's proxy sets `fly-client-ip` and overwrites any value the client
  # sent; the first `x-forwarded-for` entry is client-controlled, so keying
  # on it would let a script dodge the limit by changing the header.
  defp client_ip(conn) do
    case get_req_header(conn, "fly-client-ip") do
      [ip | _] -> ip
      [] -> conn.remote_ip |> :inet.ntoa() |> to_string()
    end
  end
end
