defmodule RolezinhoWeb.DocsLive do
  @moduledoc """
  The developer docs for humans, at `/docs` (index) and `/docs/:page`.

  Public and anonymous. Each page's HTML comes from `RolezinhoWeb.Docs`,
  rendered from the same markdown file served at its `.md` URL for LLMs,
  so the two versions can't drift. The `raw/1` here is safe because that
  HTML is rendered from repository files by
  `RolezinhoWeb.Markdown.render_trusted_doc/2`, never from user input.
  """
  use RolezinhoWeb, :live_view

  alias RolezinhoWeb.Docs

  @impl true
  def mount(_params, _session, socket), do: {:ok, assign(socket, :pages, Docs.pages())}

  @impl true
  def handle_params(params, _url, socket),
    do: {:noreply, apply_action(socket, socket.assigns.live_action, params)}

  defp apply_action(socket, :index, _params) do
    socket
    |> assign(:page_title, "Para devs")
    |> assign(:page, nil)
  end

  defp apply_action(socket, :show, %{"page" => slug}) do
    case Docs.get_page(slug) do
      %{} = page ->
        socket
        |> assign(:page_title, "#{page.title} · Para devs")
        |> assign(:page, page)
        |> assign(:html, Docs.html(page.slug))

      nil ->
        socket
        |> put_flash(:error, "Página não encontrada.")
        |> push_navigate(to: ~p"/docs")
    end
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
        <.link
          :if={@page}
          id="crumb-back"
          navigate={~p"/docs"}
          class="shrink-0 whitespace-nowrap py-3 hover:text-ink"
        >
          ← Para devs
        </.link>
        <.link
          :if={is_nil(@page)}
          id="crumb-back"
          navigate={~p"/"}
          class="shrink-0 whitespace-nowrap py-3 hover:text-ink"
        >
          ← Home
        </.link>
      </:crumb>

      <.index_view :if={is_nil(@page)} pages={@pages} />
      <.page_view :if={@page} page={@page} html={@html} pages={@pages} />
    </Layouts.app>
    """
  end

  attr :pages, :list, required: true

  defp index_view(assigns) do
    ~H"""
    <header>
      <h1 class="text-2xl font-extrabold tracking-tight">Para devs</h1>
      <p class="mt-1 text-[14px] leading-relaxed text-muted">
        Como integrar bots, planilhas e scripts com o Rolezinho. Cada página também
        existe em markdown, no mesmo conteúdo, para LLMs e agentes.
      </p>
    </header>

    <ul id="docs-pages" class="mt-6 space-y-2">
      <li :for={page <- @pages} id={"docs-page-#{page.slug}"}>
        <.link
          navigate={page.html_path}
          class="flex min-h-11 items-center gap-3 rounded-card border border-hairline bg-base-100 p-4"
        >
          <div class="min-w-0 flex-1">
            <p class="text-[15px] font-bold text-ink">{page.title}</p>
            <p class="mt-0.5 text-[13px] leading-snug text-muted">{page.summary}</p>
          </div>
          <.icon name="tabler-chevron-right" class="size-4 shrink-0 text-muted" />
        </.link>
      </li>
    </ul>

    <p class="mt-6 text-[13px] leading-relaxed text-muted">
      Agentes: comecem por <a
        id="docs-llms-link"
        href={~p"/llms.txt"}
        class="font-bold text-ink underline"
      >/llms.txt</a>.
    </p>
    """
  end

  attr :page, :map, required: true
  attr :html, :string, required: true
  attr :pages, :list, required: true

  defp page_view(assigns) do
    ~H"""
    <div
      id="docs-markdown-version"
      class="flex flex-wrap items-center gap-x-2 gap-y-1 rounded-row border border-hairline bg-surface px-3 py-2 text-[13px] text-muted"
    >
      <.icon name="tabler-markdown" class="size-4 shrink-0" />
      <span>Versão para LLMs e scripts:</span>
      <a
        id="docs-markdown-link"
        href={@page.markdown_path}
        class="font-mono font-bold text-ink underline"
      >{@page.markdown_path}</a>
    </div>

    <article id="docs-article" class={["mt-6", prose_class()]}>
      {raw(@html)}
    </article>

    <nav id="docs-other-pages" class="mt-10 border-t border-hairline pt-4">
      <p class="text-[13px] font-semibold uppercase tracking-wide text-muted">Outras páginas</p>
      <ul class="mt-2 flex flex-wrap gap-2">
        <li :for={other <- @pages} :if={other.slug != @page.slug}>
          <.link
            navigate={other.html_path}
            class="inline-flex min-h-11 items-center rounded-cta border border-hairline px-4 text-[13px] font-bold text-ink"
          >
            {other.title}
          </.link>
        </li>
      </ul>
    </nav>
    """
  end

  defp prose_class do
    [
      "text-[15px] leading-relaxed text-ink break-words",
      "[&>*+*]:mt-4",
      "[&_h1]:text-2xl [&_h1]:font-extrabold [&_h1]:tracking-tight",
      "[&_h2]:!mt-10 [&_h2]:border-t [&_h2]:border-hairline [&_h2]:pt-6 [&_h2]:text-xl [&_h2]:font-extrabold [&_h2]:tracking-tight",
      "[&_h3]:!mt-8 [&_h3]:text-[17px] [&_h3]:font-bold",
      "[&_h4]:!mt-6 [&_h4]:text-[15px] [&_h4]:font-bold",
      "[&_:is(h1,h2,h3,h4)]:scroll-mt-4",
      "[&_a.anchor]:ml-2 [&_a.anchor]:align-middle [&_a.anchor]:text-[0.7em] [&_a.anchor]:font-semibold [&_a.anchor]:text-muted [&_a.anchor]:no-underline [&_a.anchor]:after:content-['#']",
      "[&_a]:underline [&_a]:underline-offset-2 [&_a]:decoration-accent",
      "[&_ul]:list-disc [&_ul]:pl-5 [&_ol]:list-decimal [&_ol]:pl-5 [&_li+li]:mt-1.5",
      "[&_blockquote]:border-l-2 [&_blockquote]:border-accent [&_blockquote]:pl-4 [&_blockquote]:text-muted",
      "[&_:not(pre)>code]:rounded [&_:not(pre)>code]:bg-surface [&_:not(pre)>code]:px-1 [&_:not(pre)>code]:py-0.5 [&_:not(pre)>code]:font-mono [&_:not(pre)>code]:text-[0.88em]",
      "[&_pre]:overflow-x-auto [&_pre]:rounded-row [&_pre]:border [&_pre]:border-hairline [&_pre]:bg-surface [&_pre]:p-4 [&_pre]:font-mono [&_pre]:text-[12.5px] [&_pre]:leading-normal",
      "[&_table]:block [&_table]:max-w-full [&_table]:overflow-x-auto [&_table]:text-[13px]",
      "[&_th]:border-b [&_th]:border-hairline [&_th]:px-3 [&_th]:py-2 [&_th]:text-left [&_th]:font-bold",
      "[&_td]:border-b [&_td]:border-ink/8 [&_td]:px-3 [&_td]:py-2 [&_td]:align-top",
      "[&_hr]:border-hairline"
    ]
  end
end
