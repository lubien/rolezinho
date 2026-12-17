defmodule RolezinhoWeb.DocsController do
  @moduledoc """
  Serves the markdown version of the developer docs (`/agents.md`,
  `/api.md`, `/webhooks.md`, `/atualizar.md`) and the `/llms.txt` index.

  The markdown comes from `RolezinhoWeb.Docs`, the same source the HTML
  pages at `/docs/*` are rendered from, so the two versions can't drift.
  `/llms.txt` is an index of links rather than a doc page, so it stays a
  file of its own, embedded at compile time.
  """
  use RolezinhoWeb, :controller

  alias RolezinhoWeb.Docs
  alias RolezinhoWeb.Endpoint

  @llms_path Application.app_dir(:rolezinho, "priv/static/llms.txt")
  @external_resource @llms_path
  @llms_template File.read!(@llms_path)

  def api(conn, _params), do: send_markdown(conn, "api")
  def webhooks(conn, _params), do: send_markdown(conn, "webhooks")
  def agents(conn, _params), do: send_markdown(conn, "agents")
  def atualizar(conn, _params), do: send_markdown(conn, "atualizar")

  def llms(conn, _params) do
    body = String.replace(@llms_template, "https://<host>", Endpoint.url())

    conn
    |> put_resp_content_type("text/plain")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> send_resp(200, body)
  end

  defp send_markdown(conn, slug) do
    conn
    |> put_resp_content_type("text/markdown")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> send_resp(200, Docs.markdown(slug))
  end
end
