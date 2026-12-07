defmodule RolezinhoWeb.ChangelogLive do
  @moduledoc """
  The public "Novidades" page: what changed in the app, newest first.

  Anonymous, static content from `Rolezinho.Changelog`. Entries are plain
  text, so nothing here goes through markdown or `raw`.
  """
  use RolezinhoWeb, :live_view

  alias Rolezinho.Changelog

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Novidades")
     |> assign(:days, Changelog.by_date())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_admin?={@current_admin?}
      current_user={@current_user}
      page_title={@page_title}
      current_path={@current_path}
    >
      <:crumb>
        <.link id="crumb-back" navigate={~p"/"} class="shrink-0 whitespace-nowrap py-3 hover:text-ink">
          ← Home
        </.link>
      </:crumb>

      <header>
        <h1 class="text-2xl font-extrabold tracking-tight">Novidades</h1>
        <p class="mt-0.5 text-[13px] text-muted">O que mudou no Rolezinho</p>
      </header>

      <section
        :for={{date, entries} <- @days}
        id={"changelog-#{Date.to_iso8601(date)}"}
        class="mt-6"
      >
        <h2 class="text-[13px] font-semibold uppercase tracking-wide text-muted">
          {Calendar.strftime(date, "%d/%m/%Y")}
        </h2>
        <ul class="mt-2 space-y-2">
          <li
            :for={entry <- entries}
            id={"changelog-pr-#{entry.pr}"}
            class="rounded-card bg-surface p-4 shadow-card"
          >
            <p class="font-semibold text-ink">{entry.title}</p>
            <p class="mt-1 text-[14px] text-secondary">{entry.body}</p>
            <a
              href={Changelog.pr_url(entry.pr)}
              target="_blank"
              rel="noopener"
              class="mt-2 inline-block py-1 text-[13px] text-muted hover:text-ink"
            >
              #{entry.pr}
            </a>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end
