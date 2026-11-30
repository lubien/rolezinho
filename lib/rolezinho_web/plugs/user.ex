defmodule RolezinhoWeb.Plugs.User do
  @moduledoc """
  Resolves the signed-in user, if any, for the current request or socket.

  Under ADR-0002 accounts exist only for creation. This plug therefore only
  populates two assigns — `:current_user` (a `%Rolezinho.Accounts.User{}` or
  `nil`) and `:current_user_id` (integer or `nil`) — and does **not** enforce
  authentication. Enforcement is the creation controllers' and LiveViews'
  responsibility.

  The session-held key is the integer id, not the user struct: a stale
  struct would mean a renamed GitHub login shows the old value across
  requests, and there is no upside to trading a database read for that.
  """

  import Plug.Conn

  alias Rolezinho.Accounts

  @session_key :current_user_id

  @doc """
  Assigns `:current_user_id` and `:current_user` from the session, and —
  when a user is signed in — merges their persisted group unlocks into the
  session-scoped `:unlocked_groups` MapSet.

  The Admin plug set `:unlocked_groups` earlier in the pipeline from the
  cookie session; here we widen it with what the DB says this GitHub user
  has unlocked before, on any device. Anonymous requests skip the merge
  entirely and keep the session-only set.
  """
  def fetch_current_user(conn, _opts) do
    user_id = get_session(conn, @session_key)
    user = Accounts.get_user(user_id)

    conn
    |> assign(:current_user_id, user_id)
    |> assign(:current_user, user)
    |> widen_admin_if_user_admin(user)
    |> merge_persisted_group_unlocks(user_id)
  end

  # An account-flagged admin (see `Rolezinho.Accounts.make_admin_by_handle/1`)
  # gets `current_admin?` widened to true regardless of what the Admin plug
  # decided from the session `:admin?` flag. Logout wipes the user, so the
  # widening naturally goes away with it — no separate teardown needed.
  defp widen_admin_if_user_admin(conn, %Accounts.User{admin: true}),
    do: assign(conn, :current_admin?, true)

  defp widen_admin_if_user_admin(conn, _user), do: conn

  defp merge_persisted_group_unlocks(conn, nil), do: conn

  defp merge_persisted_group_unlocks(conn, user_id) do
    persisted = Rolezinho.Groups.unlocked_slugs_for_user(user_id)
    session = conn.assigns[:unlocked_groups] || MapSet.new()
    assign(conn, :unlocked_groups, MapSet.union(session, persisted))
  end

  @doc """
  Puts a user's id in the signed session.

  Called from the OAuth callback after a successful sign-in.
  """
  def put_current_user(conn, user_id) when is_integer(user_id) do
    conn
    # Regenerating the session on login is standard hygiene against fixation:
    # anything a pre-login attacker might have left in the session cannot
    # ride along into the authenticated one.
    |> configure_session(renew: true)
    |> put_session(@session_key, user_id)
  end

  @doc "Clears the session-held user id. Called from logout."
  def clear_current_user(conn) do
    conn
    |> delete_session(@session_key)
    |> configure_session(renew: true)
  end

  @doc """
  The open-redirect gate for every post-login redirect.

  Returns `path` when it is a same-origin local path, `"/"` otherwise.
  Protocol-relative (`//evil`) and backslash (`/\\evil`, which browsers
  normalize to `//evil`) forms are rejected: without this, a crafted
  `?return_to=` could send someone to a phishing page right after a genuine
  login.
  """
  @spec safe_return_to(term()) :: String.t()
  def safe_return_to("/" <> rest = path) do
    if String.starts_with?(rest, ["/", "\\"]), do: "/", else: path
  end

  def safe_return_to(_), do: "/"

  @doc "Reads the session-held user id from either a `conn` or a raw session map."
  @spec current_user_id(Plug.Conn.t() | map()) :: integer() | nil
  def current_user_id(%Plug.Conn{} = conn), do: get_session(conn, @session_key)

  def current_user_id(session) when is_map(session) do
    case Map.get(session, "current_user_id") || Map.get(session, @session_key) do
      id when is_integer(id) -> id
      _ -> nil
    end
  end

  @doc """
  on_mount hook for public LiveViews.

  Assigns `:current_user` and `:current_user_id` from the session so the same
  identity a plug reads on an HTTP request is available on the socket. The
  socket is the surface a `handle_event` would touch, so this mirrors the
  shape of `RolezinhoWeb.Plugs.Admin.on_mount/4`.

  Enforcement ("you must be signed in to see this LiveView") is deliberately
  not here — the two creation LiveViews check it themselves in `mount/3`, so
  they can carry a `return_to` from `params` cleanly. See
  `RolezinhoWeb.EventNewLive` and `RolezinhoWeb.GroupNewLive`.
  """
  def on_mount(:fetch, _params, session, socket) do
    user_id = current_user_id(session)
    user = Accounts.get_user(user_id)

    socket =
      socket
      |> Phoenix.Component.assign(:current_user_id, user_id)
      |> Phoenix.Component.assign(:current_user, user)

    # Widen `current_admin?` for an account-flagged admin — same rule the
    # plug enforces on the conn. Admin's `on_mount` ran earlier and seeded
    # the assign from the session; this only *raises* it, never lowers it.
    socket =
      case user do
        %Accounts.User{admin: true} -> Phoenix.Component.assign(socket, :current_admin?, true)
        _ -> socket
      end

    # Same widening the plug does on the conn: merge persisted unlocks with
    # the session set the Admin `on_mount` seeded a moment ago.
    socket =
      if user_id do
        persisted = Rolezinho.Groups.unlocked_slugs_for_user(user_id)
        session_set = socket.assigns[:unlocked_groups] || MapSet.new()
        Phoenix.Component.assign(socket, :unlocked_groups, MapSet.union(session_set, persisted))
      else
        socket
      end

    {:cont, track_current_path(socket)}
  end

  # `:current_path` (path plus query) feeds the layout's account chip, so
  # "Entrar" brings the visitor back to the page they were on. A
  # `handle_params` hook keeps it right across `push_patch` as well.
  defp track_current_path(socket) do
    socket
    |> Phoenix.Component.assign(:current_path, nil)
    |> Phoenix.LiveView.attach_hook(:current_path, :handle_params, fn _params, uri, socket ->
      {:cont, Phoenix.Component.assign(socket, :current_path, path_with_query(uri))}
    end)
  end

  defp path_with_query(uri) do
    case URI.parse(uri) do
      %URI{path: path, query: nil} -> path || "/"
      %URI{path: path, query: query} -> (path || "/") <> "?" <> query
    end
  end
end
