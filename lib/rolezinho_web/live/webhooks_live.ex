defmodule RolezinhoWeb.WebhooksLive do
  @moduledoc """
  The signed-in user's webhooks, at `/me/webhooks`.

    * `:index` — the list, each with its status.
    * `:new` — name + URL. A new webhook starts untested and lands on its
      own page, where the test button lives.
    * `:show` — one webhook: status, secret, test, pause, edit, delete, the
      rolezinhos it is attached to, and its recent deliveries.

  Anonymous visitors are bounced to sign-in. A webhook id belonging to
  someone else is "not found" — every lookup goes through
  `Webhooks.get_webhook/2`, scoped to the signed-in user, including inside
  each handler.

  The test runs in `start_async`: it waits on someone else's server for up
  to a few seconds and must not freeze the page.
  """
  use RolezinhoWeb, :live_view

  alias Rolezinho.Webhooks
  alias Rolezinho.Webhooks.Webhook

  @impl true
  def mount(_params, _session, socket) do
    case socket.assigns.current_user do
      nil ->
        {:ok, push_navigate(socket, to: ~p"/entrar?return_to=/me/webhooks")}

      _user ->
        {:ok, assign(socket, page_title: "Webhooks", testing?: false, show_secret?: false)}
    end
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params) do
    assign(socket, :webhooks, Webhooks.list_webhooks(socket.assigns.current_user))
  end

  defp apply_action(socket, :new, _params) do
    assign(socket, :form, to_form(Webhooks.change_webhook(%Webhook{})))
  end

  defp apply_action(socket, :show, %{"id" => id}) do
    with {webhook_id, ""} <- Integer.parse(id),
         %Webhook{} = webhook <- Webhooks.get_webhook(socket.assigns.current_user, webhook_id) do
      socket
      |> assign(:show_secret?, false)
      |> assign_webhook(webhook)
    else
      _not_found ->
        socket
        |> put_flash(:error, "Webhook não encontrado.")
        |> push_navigate(to: ~p"/me/webhooks")
    end
  end

  defp assign_webhook(socket, %Webhook{} = webhook) do
    socket
    |> assign(:webhook, webhook)
    |> assign(:page_title, "Webhook · #{webhook.name}")
    |> assign(:form, to_form(Webhooks.change_webhook(webhook)))
    |> assign(:subscriptions, Webhooks.list_subscribed_events(webhook))
    |> assign(:deliveries, Webhooks.list_deliveries(webhook))
  end

  # ---------- Events ----------

  @impl true
  def handle_event("validate", %{"webhook" => params}, socket) do
    base = if socket.assigns.live_action == :show, do: socket.assigns.webhook, else: %Webhook{}
    changeset = base |> Webhooks.change_webhook(params) |> Map.put(:action, :validate)
    {:noreply, assign(socket, :form, to_form(changeset))}
  end

  def handle_event("create", %{"webhook" => params}, socket) do
    case Webhooks.create_webhook(socket.assigns.current_user, params) do
      {:ok, webhook} ->
        {:noreply,
         socket
         |> put_flash(:info, "Webhook criado. Agora teste pra ativar.")
         |> push_navigate(to: ~p"/me/webhooks/#{webhook.id}")}

      {:error, :limit_reached} ->
        {:noreply, put_flash(socket, :error, "Você chegou no limite de webhooks.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("update", %{"webhook" => params}, socket) do
    with %Webhook{} = webhook <- owned_webhook(socket),
         {:ok, updated} <- Webhooks.update_webhook(webhook, params) do
      {:noreply, socket |> put_flash(:info, "Webhook salvo.") |> assign_webhook(updated)}
    else
      nil -> {:noreply, gone(socket)}
      {:error, changeset} -> {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("test", _params, socket) do
    case owned_webhook(socket) do
      %Webhook{} = webhook ->
        {:noreply,
         socket
         |> assign(:testing?, true)
         |> start_async(:test_webhook, fn -> Webhooks.test_webhook(webhook) end)}

      nil ->
        {:noreply, gone(socket)}
    end
  end

  def handle_event("toggle_enabled", _params, socket) do
    with %Webhook{} = webhook <- owned_webhook(socket),
         {:ok, updated} <- Webhooks.set_enabled(webhook, not webhook.enabled) do
      {:noreply, assign_webhook(socket, updated)}
    else
      _error -> {:noreply, gone(socket)}
    end
  end

  def handle_event("toggle_secret", _params, socket) do
    {:noreply, update(socket, :show_secret?, &(not &1))}
  end

  def handle_event("delete", _params, socket) do
    case owned_webhook(socket) do
      %Webhook{} = webhook ->
        {:ok, _deleted} = Webhooks.delete_webhook(webhook)

        {:noreply,
         socket
         |> put_flash(:info, "Webhook excluído e removido de todos os rolês.")
         |> push_navigate(to: ~p"/me/webhooks")}

      nil ->
        {:noreply, gone(socket)}
    end
  end

  @impl true
  def handle_async(:test_webhook, {:ok, result}, socket) do
    socket = assign(socket, :testing?, false)
    webhook = owned_webhook(socket)

    socket =
      case result do
        {:ok, _webhook} -> put_flash(socket, :info, "Teste passou. O webhook está pronto.")
        {:error, reason} -> put_flash(socket, :error, test_error_message(reason))
      end

    {:noreply, if(webhook, do: assign_webhook(socket, webhook), else: gone(socket))}
  end

  def handle_async(:test_webhook, {:exit, _reason}, socket) do
    {:noreply,
     socket
     |> assign(:testing?, false)
     |> put_flash(:error, "O teste falhou de um jeito inesperado. Tenta de novo.")}
  end

  defp owned_webhook(socket) do
    Webhooks.get_webhook(socket.assigns.current_user, socket.assigns.webhook.id)
  end

  defp gone(socket) do
    socket
    |> put_flash(:error, "Webhook não encontrado.")
    |> push_navigate(to: ~p"/me/webhooks")
  end

  defp test_error_message(:too_soon), do: "Espera uns segundos antes de testar de novo."

  defp test_error_message({:http_status, status}),
    do: "O teste falhou: o servidor respondeu HTTP #{status}. Precisa responder 2xx."

  defp test_error_message(reason), do: "O teste falhou: #{Webhooks.error_label(reason)}."

  # ---------- Render ----------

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
      <div class="mx-auto max-w-[640px] px-2 py-6">
        <header class="mb-6">
          <div class="flex items-center gap-2 text-[11px] font-bold text-muted">
            <.link navigate={~p"/me"} class="underline">Preferências</.link>
            <span>/</span>
            <.link :if={@live_action != :index} navigate={~p"/me/webhooks"} class="underline">
              Webhooks
            </.link>
            <span :if={@live_action == :index}>Webhooks</span>
          </div>
          <h1 class="mt-2 text-2xl font-extrabold tracking-tight">
            {header_title(assigns)}
          </h1>
          <p :if={@live_action == :index} class="mt-1 text-[13px] leading-relaxed text-muted">
            Um webhook avisa outro sistema (um bot, uma planilha, um script) quando um
            rolê seu muda. Cria aqui uma vez, testa, e liga nos rolês que quiser.
            Formato, assinatura e exemplos de código: <.link
              id="webhooks-docs-link"
              navigate={~p"/docs/webhooks"}
              class="font-bold text-ink underline"
            >documentação de webhooks</.link>.
          </p>
        </header>

        <.list_view :if={@live_action == :index} webhooks={@webhooks} />
        <.new_view :if={@live_action == :new} form={@form} />
        <.show_view
          :if={@live_action == :show}
          webhook={@webhook}
          form={@form}
          subscriptions={@subscriptions}
          deliveries={@deliveries}
          testing?={@testing?}
          show_secret?={@show_secret?}
        />
      </div>
    </Layouts.app>
    """
  end

  defp header_title(%{live_action: :index}), do: "Webhooks"
  defp header_title(%{live_action: :new}), do: "Novo webhook"
  defp header_title(%{live_action: :show, webhook: webhook}), do: webhook.name

  # ---------- Index ----------

  attr :webhooks, :list, required: true

  defp list_view(assigns) do
    ~H"""
    <div class="flex items-center justify-end">
      <.link
        id="new-webhook-link"
        navigate={~p"/me/webhooks/novo"}
        class="inline-flex min-h-11 items-center gap-1.5 rounded-cta bg-ink px-3 py-2 text-[12px] font-bold text-ink-content shadow-cta"
      >
        <.icon name="tabler-plus" class="size-4" /> Novo webhook
      </.link>
    </div>

    <ul :if={@webhooks != []} id="webhooks" class="mt-4 space-y-2">
      <li :for={webhook <- @webhooks} id={"webhook-#{webhook.id}"}>
        <.link
          navigate={~p"/me/webhooks/#{webhook.id}"}
          class="flex items-center gap-3 rounded-card border border-hairline bg-base-100 p-4"
        >
          <div class="min-w-0 flex-1">
            <p class="truncate text-[13px] font-bold text-ink">{webhook.name}</p>
            <p class="mt-0.5 truncate font-mono text-[11px] text-muted">{url_host(webhook.url)}</p>
          </div>
          <.webhook_status webhook={webhook} />
          <.icon name="tabler-chevron-right" class="size-4 shrink-0 text-muted" />
        </.link>
      </li>
    </ul>

    <div
      :if={@webhooks == []}
      id="webhooks-empty"
      class="mt-4 rounded-card border border-hairline bg-base-100 p-6 text-center"
    >
      <p class="text-[13px] font-semibold text-ink">Nenhum webhook ainda.</p>
      <p class="mt-1 text-[11px] text-muted">Cria o primeiro pra receber os avisos dos seus rolês.</p>
    </div>
    """
  end

  # ---------- New ----------

  attr :form, Phoenix.HTML.Form, required: true

  defp new_view(assigns) do
    ~H"""
    <.form for={@form} id="webhook-form" phx-change="validate" phx-submit="create" class="space-y-4">
      <.webhook_fields form={@form} />
      <div class="flex items-center justify-between gap-3">
        <.link navigate={~p"/me/webhooks"} class="text-[12px] font-bold text-muted underline">
          Cancelar
        </.link>
        <button
          type="submit"
          class="inline-flex min-h-11 items-center gap-1.5 rounded-cta bg-ink px-4 py-2.5 text-[13px] font-bold text-ink-content shadow-cta"
        >
          <.icon name="tabler-check" class="size-4" /> Criar webhook
        </button>
      </div>
    </.form>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true

  defp webhook_fields(assigns) do
    ~H"""
    <div class="space-y-3 rounded-card border border-hairline bg-base-100 p-4">
      <.input
        field={@form[:name]}
        type="text"
        label="Nome"
        maxlength="80"
        placeholder="Ex: bot do grupo, planilha"
        autocomplete="off"
      />
      <.input
        field={@form[:url]}
        type="url"
        label="URL"
        placeholder="https://..."
        autocomplete="off"
        inputmode="url"
      />
      <p class="text-[11px] text-muted">
        Precisa ser <code>https://</code> e um endereço público. A gente manda um POST
        com JSON assinado pra essa URL.
      </p>
    </div>
    """
  end

  # ---------- Show ----------

  attr :webhook, Webhook, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :subscriptions, :list, required: true
  attr :deliveries, :list, required: true
  attr :testing?, :boolean, required: true
  attr :show_secret?, :boolean, required: true

  defp show_view(assigns) do
    ~H"""
    <section id="webhook-status" class="rounded-card border border-hairline bg-base-100 p-4">
      <div class="flex items-start justify-between gap-3">
        <div class="min-w-0">
          <p class="break-all font-mono text-[12px] text-ink">{@webhook.url}</p>
          <p class="mt-2 text-[12px] text-ink">{status_explanation(@webhook)}</p>
        </div>
        <.webhook_status webhook={@webhook} />
      </div>

      <div class="mt-4 flex flex-wrap gap-2">
        <button
          id="test-webhook"
          type="button"
          phx-click="test"
          disabled={@testing?}
          class="inline-flex min-h-11 items-center gap-1.5 rounded-cta bg-ink px-4 py-2.5 text-[13px] font-bold text-ink-content shadow-cta disabled:opacity-40"
        >
          <.icon name="tabler-send" class="size-4" />
          {if @testing?, do: "Testando…", else: "Testar"}
        </button>
        <button
          :if={@webhook.verified_at}
          id="toggle-webhook"
          type="button"
          phx-click="toggle_enabled"
          class="inline-flex min-h-11 items-center gap-1.5 rounded-cta border border-hairline px-4 py-2.5 text-[13px] font-bold text-ink"
        >
          <.icon
            name={if @webhook.enabled, do: "tabler-player-pause", else: "tabler-player-play"}
            class="size-4"
          />
          {if @webhook.enabled, do: "Pausar em todos os rolês", else: "Retomar"}
        </button>
      </div>
    </section>

    <section class="mt-3 rounded-card border border-hairline bg-base-100 p-4">
      <h2 class="text-[13px] font-extrabold">Segredo de assinatura</h2>
      <p class="mt-0.5 text-[11px] leading-snug text-muted">
        Cada envio leva o cabeçalho <code>X-Rolezinho-Signature: t=…,v1=…</code>:
        um HMAC-SHA256 de <code>t.corpo</code> com esse segredo. Confere ele do seu
        lado pra saber que o aviso veio daqui.
      </p>
      <div class="mt-3 flex items-center gap-2">
        <code
          id="webhook-secret"
          class="min-w-0 flex-1 overflow-x-auto rounded-row border border-hairline bg-surface px-3 py-2 font-mono text-[12px] text-ink"
        >{if @show_secret?, do: @webhook.secret, else: "whsec_••••••••••••"}</code>
        <button
          id="toggle-secret"
          type="button"
          phx-click="toggle_secret"
          class="min-h-11 shrink-0 rounded-row border border-hairline px-3 text-[12px] font-bold text-ink"
        >
          {if @show_secret?, do: "Esconder", else: "Mostrar"}
        </button>
      </div>
    </section>

    <section class="mt-3 rounded-card border border-hairline bg-base-100 p-4">
      <h2 class="text-[13px] font-extrabold">Usado em</h2>
      <ul :if={@subscriptions != []} id="webhook-events" class="mt-2 divide-y divide-ink/8">
        <li :for={subscription <- @subscriptions} class="flex items-center gap-3 py-2">
          <.link
            navigate={~p"/admin/r/#{subscription.event.slug}/webhooks"}
            class="min-w-0 flex-1 truncate text-[13px] font-bold text-ink underline"
          >
            {subscription.event.title}
          </.link>
          <span :if={not subscription.enabled} class="text-[11px] font-bold text-muted">pausado</span>
        </li>
      </ul>
      <p :if={@subscriptions == []} class="mt-1 text-[11px] text-muted">
        Nenhum rolê ainda. Liga o webhook na tela de edição de um rolê seu.
      </p>
    </section>

    <section class="mt-3 rounded-card border border-hairline bg-base-100 p-4">
      <h2 class="text-[13px] font-extrabold">Envios recentes</h2>
      <ul :if={@deliveries != []} id="webhook-deliveries" class="mt-2 divide-y divide-ink/8">
        <li :for={delivery <- @deliveries} class="flex items-center gap-3 py-2 text-[12px]">
          <span class="w-20 shrink-0 font-bold text-ink">{delivery_state_label(delivery.state)}</span>
          <span class="min-w-0 flex-1 truncate text-ink">
            {delivery.type}<span :if={delivery.event_slug} class="text-muted"> · {delivery.event_slug}</span>
          </span>
          <span class="shrink-0 text-muted">{delivery_detail(delivery)}</span>
        </li>
      </ul>
      <p :if={@deliveries == []} class="mt-1 text-[11px] text-muted">Nada enviado ainda.</p>
    </section>

    <.form
      for={@form}
      id="webhook-form"
      phx-change="validate"
      phx-submit="update"
      class="mt-6 space-y-3"
    >
      <h2 class="text-[13px] font-extrabold">Editar</h2>
      <.webhook_fields form={@form} />
      <p class="text-[11px] text-muted">Trocar a URL exige um novo teste.</p>
      <button
        type="submit"
        class="inline-flex min-h-11 items-center gap-1.5 rounded-cta border border-hairline px-4 py-2.5 text-[13px] font-bold text-ink"
      >
        Salvar
      </button>
    </.form>

    <div class="mt-8 border-t border-hairline pt-4">
      <button
        id="delete-webhook"
        type="button"
        phx-click="delete"
        data-confirm={"Excluir \"#{@webhook.name}\"? Ele sai de todos os rolês."}
        class="min-h-11 rounded-row border border-danger/30 px-4 text-[12px] font-bold text-danger"
      >
        Excluir webhook
      </button>
    </div>
    """
  end

  attr :webhook, Webhook, required: true

  defp webhook_status(assigns) do
    assigns = assign(assigns, :status, Webhook.status(assigns.webhook))

    ~H"""
    <span
      data-status={@status}
      class="inline-flex shrink-0 items-center gap-1.5 rounded-full border border-hairline px-2 py-1 text-[11px] font-bold text-ink"
    >
      <span class={["size-2 rounded-full", status_dot(@status)]}></span>
      {status_label(@status)}
    </span>
    """
  end

  defp status_label(:ready), do: "Pronto"
  defp status_label(:untested), do: "Não testado"
  defp status_label(:paused), do: "Pausado"
  defp status_label(:auto_disabled), do: "Desativado"

  defp status_dot(:ready), do: "bg-accent"
  defp status_dot(:untested), do: "bg-warning"
  defp status_dot(:paused), do: "bg-muted"
  defp status_dot(:auto_disabled), do: "bg-danger"

  defp status_explanation(%Webhook{} = webhook) do
    case Webhook.status(webhook) do
      :ready ->
        "Pronto. Recebe os avisos dos rolês onde estiver ligado."

      :untested ->
        "Ainda não testado. Aperta Testar: quando a URL responder 2xx, ele fica pronto."

      :paused ->
        "Pausado. Nenhum rolê manda aviso pra ele até você retomar."

      :auto_disabled ->
        "Desativado depois de #{Webhooks.max_consecutive_failures()} envios seguidos com falha. " <>
          "Corrige o servidor e testa de novo pra reativar."
    end
  end

  defp delivery_state_label(:succeeded), do: "Entregue"
  defp delivery_state_label(:failed), do: "Falhou"
  defp delivery_state_label(:pending), do: "Tentando"
  defp delivery_state_label(:skipped), do: "Ignorado"

  defp delivery_detail(delivery) do
    [
      delivery.response_status && "HTTP #{delivery.response_status}",
      delivery.error,
      Calendar.strftime(delivery.updated_at, "%d/%m %H:%M")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp url_host(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) -> host
      %URI{} -> url
    end
  end
end
