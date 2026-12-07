defmodule RolezinhoWeb.OgImageController do
  @moduledoc """
  Serves an event's link-preview image at `/r/:slug/og.png`.

  Always answers 200 with a PNG — a generic card for an unknown, archived, or
  group-locked event — so a chat preview never breaks. The response does not
  depend on the caller's session (see `RolezinhoWeb.OgImage`), which is what
  makes it safe to cache publicly.
  """

  use RolezinhoWeb, :controller

  alias Rolezinho.Event
  alias Rolezinho.Events
  alias Rolezinho.Groups
  alias RolezinhoWeb.OgImage

  def show(conn, %{"slug" => slug}) do
    {:ok, png} = slug |> card_for() |> OgImage.render_png()

    conn
    |> put_resp_content_type("image/png", nil)
    |> put_resp_header("cache-control", "public, max-age=300")
    |> send_resp(200, png)
  end

  defp card_for(slug) do
    case Events.find(slug, visibility: :public) do
      %Event{group_id: nil} = event -> OgImage.build_card(event, nil)
      %Event{group_id: group_id} = event -> OgImage.build_card(event, Groups.get(group_id))
      nil -> OgImage.build_card(nil, nil)
    end
  end
end
