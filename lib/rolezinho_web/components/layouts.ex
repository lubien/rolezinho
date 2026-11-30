defmodule RolezinhoWeb.Layouts do
  @moduledoc """
  Holds layouts and related functionality used across the application.
  """
  use RolezinhoWeb, :html

  alias Rolezinho.Accounts.User

  embed_templates "layouts/*"

  @doc """
  Renders the app shell.

  Shaped for the one context this product actually has: a phone, held in one
  hand, opened from a link someone pasted into a group chat. So the frame is a
  single column and the content scrolls inside a viewport pinned to `dvh` —
  `vh` would put the bottom of the page under Safari's toolbar.

  The bottom of the frame belongs to the screen's own action, not to
  navigation. This app has two destinations, which is not enough to earn a
  permanent bar: a tab bar would spend the most reachable strip of the screen
  on switching between two places while the thing someone came to do — join the
  list — scrolled away above it. Screens pass that action through `:action`,
  where it stays put and clears the home indicator via the safe-area inset.

  The top of the frame is one compact row. On the left, the screen's
  breadcrumb (`:crumb`), so the way back costs no extra row of its own. On the
  right, the account: "Fazer login" for a visitor, their avatar once signed in.
  Guests never need an account to join a list, so sign-in stays a secondary
  pill — it nudges without reading as a gate. The label is deliberately not
  "Entrar": on the event page that word already means joining the list.
  Sign-in returns to `:current_path`, which the `User` `on_mount` hook keeps up
  to date. Screens that are themselves part of signing in pass
  `account_bar?={false}`.

  On a desktop the same column simply centres. There is no wide layout, because
  a second column would be built for a reader this product does not have.
  """
  attr :flash, :map, required: true
  attr :current_admin?, :boolean, default: false
  # Signed-in user (or nil). Passed through so screens can render the avatar
  # and logout link in their header. Kept off `current_scope` on purpose: this
  # project has no `current_scope` (see AGENTS.md).
  attr :current_user, :any, default: nil
  attr :page_title, :string, default: nil
  attr :current_path, :string, default: nil, doc: "where sign-in returns to"
  attr :account_bar?, :boolean, default: true

  attr :top_bar_class, :string,
    default: nil,
    doc: "width classes matching a screen whose content column is narrower than the frame"

  slot :inner_block, required: true

  slot :crumb,
    doc: "the way back (link and location), shown at the left of the top bar"

  slot :action,
    doc: "pinned to the bottom of the viewport: the screen's primary action, never navigation"

  def app(assigns) do
    ~H"""
    <div class="flex h-dvh flex-col bg-canvas">
      <%!-- `relative z-10` puts everything rendered in the page — including the
           fixed bottom sheets — in a stacking layer above the action bar below.
           Without it, mobile browsers can paint the bar over an open sheet's
           buttons, since the bar comes later in the DOM. --%>
      <main class="relative z-10 flex-1 overflow-y-auto overscroll-contain px-5 pb-6 pt-[max(2rem,env(safe-area-inset-top))]">
        <div class="mx-auto max-w-[420px] md:max-w-[52rem] xl:max-w-[72rem]">
          <.top_bar
            :if={@account_bar?}
            crumb={@crumb}
            class={@top_bar_class}
            current_user={@current_user}
            current_path={@current_path}
          />
          {render_slot(@inner_block)}
        </div>
      </main>

      <%!-- Hidden while a bottom sheet is open (`BottomSheet.show/2`): on some
           mobile browsers the bar paints over an open sheet's buttons no matter
           the stacking order, so the sheet gets the bottom of the screen alone. --%>
      <div
        :if={@action != []}
        id="app-action-bar"
        class="shrink-0 border-t border-hairline bg-canvas px-5 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]"
      >
        <div class="mx-auto max-w-[420px] md:max-w-[52rem] xl:max-w-[72rem]">
          {render_slot(@action)}
        </div>
      </div>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  attr :crumb, :list, required: true
  attr :class, :string, default: nil
  attr :current_user, :any, required: true
  attr :current_path, :string, required: true

  # The account links are plain `href`s, not `navigate`: the layout also wraps
  # the admin live_session, and navigating across live_sessions forces a full
  # reload anyway (see `.claude/rules/liveview.md`).
  defp top_bar(assigns) do
    ~H"""
    <nav
      id="top-bar"
      aria-label="Navegação"
      class={["-mt-4 mb-2 flex items-center gap-3", @class]}
    >
      <div
        :if={@crumb != []}
        id="top-bar-crumb"
        class="flex min-w-0 flex-1 items-center gap-2 text-xs text-muted"
      >
        {render_slot(@crumb)}
      </div>
      <div class="ml-auto flex shrink-0 items-center gap-1.5">
        <.account_links current_user={@current_user} current_path={@current_path} />
      </div>
    </nav>
    """
  end

  attr :current_user, :any, required: true
  attr :current_path, :string, required: true

  defp account_links(assigns) do
    ~H"""
    <%= if @current_user do %>
      <a
        id="account-me-link"
        href={~p"/me"}
        class={[
          "grid size-11 place-items-center rounded-full text-ink",
          "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
          if(@current_user.avatar_url, do: "", else: "bg-ink/[0.06]")
        ]}
        aria-label={"Suas preferências (conectado como #{User.display_name(@current_user)})"}
      >
        <%= if @current_user.avatar_url do %>
          <img
            src={@current_user.avatar_url}
            alt={"Avatar de #{User.display_name(@current_user)}"}
            class="size-9 rounded-full ring-1 ring-ink/10"
            referrerpolicy="no-referrer"
          />
        <% else %>
          <.icon name="tabler-user-circle" class="size-5" />
        <% end %>
      </a>
    <% else %>
      <a
        id="account-me-link"
        href={~p"/me"}
        class="grid size-11 place-items-center rounded-full bg-ink/[0.06] text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
        aria-label="Suas preferências"
      >
        <.icon name="tabler-settings" class="size-5" />
      </a>
      <a
        id="account-sign-in-link"
        href={sign_in_href(@current_path)}
        class="inline-flex h-11 items-center gap-1.5 rounded-full bg-ink/[0.06] px-4 text-[13px] font-bold text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
      >
        <.icon name="tabler-login-2" class="size-[18px]" /> Fazer login
      </a>
    <% end %>
    """
  end

  defp sign_in_href(nil), do: ~p"/entrar"
  defp sign_in_href(path), do: ~p"/entrar?#{[return_to: path]}"

  @doc """
  Shows the flash group with standard titles and content.
  """
  attr :flash, :map, required: true
  attr :id, :string, default: "flash-group"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="tabler-refresh" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="tabler-refresh" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Dark/light theme toggle.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="relative flex flex-row items-center border border-base-300 bg-base-200 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border border-base-300 bg-base-100 shadow-sm left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="relative flex p-2 cursor-pointer w-1/3 justify-center"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
        title="Sistema"
      >
        <.icon name="tabler-device-desktop" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="relative flex p-2 cursor-pointer w-1/3 justify-center"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
        title="Claro"
      >
        <.icon name="tabler-sun" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="relative flex p-2 cursor-pointer w-1/3 justify-center"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
        title="Escuro"
      >
        <.icon name="tabler-moon" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
