defmodule RolezinhoWeb.AuthController do
  @moduledoc """
  GitHub OAuth flow (ADR-0002).

  Three actions:

    * `request/2` — kicked off by `Ueberauth` when the browser hits
      `GET /auth/github`. This controller is only reached in the failure
      branch of the plug pipeline; the success case redirects to GitHub
      directly. We keep the action here so a strategy without a working
      plug (typically, missing credentials) still returns a legible error
      to the visitor.

    * `callback/2` — GitHub redirects back here with a signed response.
      Ueberauth writes either `%Ueberauth.Auth{}` or `%Ueberauth.Failure{}`
      into `conn.assigns[:ueberauth_auth]` / `[:ueberauth_failure]` before
      this action runs. On success, we upsert the user, put the id in the
      session, and redirect to `return_to` (validated) or the home page.

    * `delete/2` — logout. Wipes the user id from the session and returns
      to the home page.

  GitHub only sends `code` and `state` back to the callback, so a
  `?return_to=` on `/auth/github` would be lost on the way. The
  `stash_return_to` plug runs before `Ueberauth` on the request and keeps the
  validated path in the session; the callback pops it from there.
  """
  use RolezinhoWeb, :controller

  plug :stash_return_to when action == :request
  plug Ueberauth

  alias Rolezinho.Accounts
  alias Rolezinho.Accounts.User
  alias RolezinhoWeb.Plugs.User, as: UserPlug

  # ---------- request ----------

  # Reached only when Ueberauth itself couldn't start the flow (missing
  # provider configuration, for instance). The plug redirects on success.
  def request(conn, _params) do
    conn
    |> put_flash(:error, "Não deu pra iniciar o login com GitHub. Confere as configurações.")
    |> redirect(to: ~p"/")
  end

  # ---------- callback ----------

  def callback(%{assigns: %{ueberauth_failure: _fails}} = conn, params) do
    {conn, return_to} = pop_return_to(conn, params)

    conn
    |> put_flash(:error, "Login com GitHub cancelado ou falhou. Tenta de novo.")
    |> redirect(to: sign_in_path(return_to))
  end

  def callback(%{assigns: %{ueberauth_auth: auth}} = conn, params) do
    {conn, return_to} = pop_return_to(conn, params)
    attrs = auth_to_attrs(auth)

    case Accounts.find_or_create_by_github(attrs) do
      {:ok, %User{} = user} ->
        conn
        |> UserPlug.put_current_user(user.id)
        |> put_flash(:info, "Beleza, entrou como @#{user.github_login}.")
        |> redirect(to: return_to)

      {:error, _changeset} ->
        conn
        |> put_flash(:error, "Não deu pra salvar seu perfil. Tenta de novo.")
        |> redirect(to: sign_in_path(return_to))
    end
  end

  # ---------- logout ----------

  def delete(conn, _params) do
    conn
    |> UserPlug.clear_current_user()
    |> put_flash(:info, "Você saiu.")
    |> redirect(to: ~p"/")
  end

  # ---------- helpers ----------

  # Normalizes the Ueberauth response into the shape the Accounts context
  # expects (string keys mirroring the DB columns). Every field is optional
  # except `github_id` and `github_login`, which are needed to identify the
  # user across sign-ins.
  defp auth_to_attrs(%Ueberauth.Auth{} = auth) do
    info = auth.info || %Ueberauth.Auth.Info{}

    %{
      "github_id" => auth.uid,
      "github_login" => to_string(info.nickname || ""),
      "name" => info.name,
      "email" => info.email,
      "avatar_url" => info.image
    }
  end

  defp stash_return_to(conn, _opts) do
    case conn.params do
      %{"return_to" => return_to} when is_binary(return_to) and return_to != "" ->
        put_session(conn, return_to_session_key(), UserPlug.safe_return_to(return_to))

      _ ->
        delete_session(conn, return_to_session_key())
    end
  end

  # The session copy wins; the query param is a fallback for a callback that
  # did carry it (and is validated all the same).
  defp pop_return_to(conn, params) do
    return_to = get_session(conn, return_to_session_key()) || params["return_to"]
    {delete_session(conn, return_to_session_key()), UserPlug.safe_return_to(return_to)}
  end

  defp sign_in_path("/"), do: ~p"/entrar"
  defp sign_in_path(return_to), do: ~p"/entrar?#{[return_to: return_to]}"

  defp return_to_session_key, do: :oauth_return_to
end
