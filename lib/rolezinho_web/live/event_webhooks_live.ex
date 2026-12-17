defmodule RolezinhoWeb.EventWebhooksLive do
  @moduledoc """
  Which of the owner's webhooks a rolezinho notifies, and about what, at
  `/admin/r/:slug/webhooks`.

  Owner only: the signed-in user in `events.created_by_user_id`. Unlike the
  edit screen, holding the organizer token or the admin flag is not enough
  — the webhook sends the event's data to an address of the owner's
  choosing (see `Rolezinho.Webhooks`). Every handler re-checks ownership
  against a fresh copy of the event, since a socket message doesn't need
  the page's buttons to exist.

  Each of the owner's webhooks shows up once: attached (with topic chips
  and a pause for this rolê) or not. Only a webhook that passed its test
  can be attached.
  """
  use RolezinhoWeb, :live_view

  alias Phoenix.LiveView.JS
  alias Rolezinho.Event
  alias Rolezinho.Events
  alias Rolezinho.Webhooks
  alias Rolezinho.Webhooks.Subscription
  alias Rolezinho.Webhooks.Topic
  alias Rolezinho.Webhooks.Webhook

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    user = socket.assigns.current_user

    case Events.find(slug) do
      %Event{} = event when is_nil(user) ->
        {:ok,
         push_navigate(socket,
           to: "/entrar?" <> URI.encode_query(return_to: "/admin/r/#{event.slug}/webhooks")
         )}

      %Event{} = event ->
        if Webhooks.owner?(user, event) do
          {:ok,
           socket
           |> assign(:page_title, "Webhooks · #{event.title}")
           |> assign(:event, event)
           |> assign_rows()}
        else
          {:ok,
           socket
           |> put_flash(:error, "Só quem criou o rolê configura os webhooks dele.")
           |> push_navigate(to: ~p"/r/#{event.slug}")}
        end

      nil ->
        {:ok,
         socket |> put_flash(:error, "Rolezinho não encontrado.") |> push_navigate(to: ~p"/")}
    end
  end

  defp assign_rows(socket) do
    assign(
      socket,
      :rows,
      Webhooks.list_for_event(socket.assigns.current_user, socket.assigns.event)
    )
  end

  @impl true
  def handle_event("attach", %{"webhook" => webhook_id}, socket) do
    put_subscription(socket, webhook_id, fn _subscription ->
      %{"topics" => Topic.all(), "enabled" => true}
    end)
  end

  def handle_event("toggle_topic", %{"webhook" => webhook_id, "topic" => topic}, socket) do
    put_subscription(socket, webhook_id, fn
      %Subscription{topics: topics} ->
        if topic in topics,
          do: %{"topics" => List.delete(topics, topic)},
          else: %{"topics" => [topic | topics]}

      nil ->
        nil
    end)
  end

  def handle_event("toggle_enabled", %{"webhook" => webhook_id}, socket) do
    put_subscription(socket, webhook_id, fn
      %Subscription{enabled: enabled} -> %{"enabled" => not enabled}
      nil -> nil
    end)
  end

  def handle_event("detach", %{"webhook" => webhook_id}, socket) do
    with {:ok, event} <- fresh_owned_event(socket),
         {:ok, id} <- parse_id(webhook_id),
         :ok <- Webhooks.remove_subscription(socket.assigns.current_user, event, id) do
      {:noreply, socket |> assign(:event, event) |> assign_rows()}
    else
      error -> {:noreply, handle_error(socket, error)}
    end
  end

  # `attrs_fun` gets the stored subscription (or nil) and returns the
  # attributes to write, or nil when there is nothing to change. Toggles are
  # computed from the stored state, not from what the page last rendered.
  defp put_subscription(socket, webhook_id, attrs_fun) do
    with {:ok, event} <- fresh_owned_event(socket),
         {:ok, id} <- parse_id(webhook_id),
         %{} = attrs <- attrs_fun.(Webhooks.get_subscription(event, id)),
         {:ok, _subscription} <-
           Webhooks.put_subscription(socket.assigns.current_user, event, id, attrs) do
      {:noreply, socket |> assign(:event, event) |> assign_rows()}
    else
      error -> {:noreply, handle_error(socket, error)}
    end
  end

  # `phx-value-*` sends the id as a string and `JS.push` as an integer;
  # anything else is a forged message.
  defp parse_id(id) when is_integer(id), do: {:ok, id}

  defp parse_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {id, ""} -> {:ok, id}
      _invalid -> {:error, :invalid_id}
    end
  end

  defp parse_id(_id), do: {:error, :invalid_id}

  defp fresh_owned_event(socket) do
    case Events.find(socket.assigns.event.slug) do
      %Event{} = event ->
        if Webhooks.owner?(socket.assigns.current_user, event),
          do: {:ok, event},
          else: {:error, :forbidden}

      nil ->
        {:error, :forbidden}
    end
  end

  defp handle_error(socket, {:error, :forbidden}) do
    socket
    |> put_flash(:error, "Só quem criou o rolê configura os webhooks dele.")
    |> push_navigate(to: ~p"/r/#{socket.assigns.event.slug}")
  end

  defp handle_error(socket, {:error, :not_verified}),
    do: put_flash(socket, :error, "Testa o webhook antes de ligar ele num rolê.")

  defp handle_error(socket, _error),
    do: socket |> put_flash(:error, "Não deu pra salvar.") |> assign_rows()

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
            <.link navigate={~p"/admin/r/#{@event.slug}/edit"} class="truncate underline">
              {@event.title}
            </.link>
            <span>/</span>
            <span>Webhooks</span>
          </div>
          <h1 class="mt-2 text-2xl font-extrabold tracking-tight">Webhooks do rolê</h1>
          <p class="mt-1 text-[13px] leading-relaxed text-muted">
            Escolhe quais webhooks seus esse rolê avisa, e sobre o quê. Pra criar ou
            testar um webhook, vai em <.link
              navigate={~p"/me/webhooks"}
              class="font-bold text-ink underline"
            >Preferências</.link>. Como receber os avisos: <.link
              id="event-webhooks-docs-link"
              navigate={~p"/docs/webhooks"}
              class="font-bold text-ink underline"
            >documentação de webhooks</.link>.
          </p>
        </header>

        <ul :if={@rows != []} id="event-webhooks" class="space-y-2">
          <.webhook_row :for={row <- @rows} webhook={row.webhook} subscription={row.subscription} />
        </ul>

        <div
          :if={@rows == []}
          id="event-webhooks-empty"
          class="rounded-card border border-hairline bg-base-100 p-6 text-center"
        >
          <p class="text-[13px] font-semibold text-ink">Você ainda não tem webhooks.</p>
          <.link
            navigate={~p"/me/webhooks/novo"}
            class="mt-3 inline-flex min-h-11 items-center gap-1.5 rounded-cta bg-ink px-4 py-2.5 text-[13px] font-bold text-ink-content shadow-cta"
          >
            <.icon name="tabler-plus" class="size-4" /> Criar webhook
          </.link>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :webhook, Webhook, required: true
  attr :subscription, Subscription, default: nil

  defp webhook_row(assigns) do
    ~H"""
    <li
      id={"event-webhook-#{@webhook.id}"}
      class="rounded-card border border-hairline bg-base-100 p-4"
    >
      <div class="flex items-start justify-between gap-3">
        <div class="min-w-0">
          <p class="truncate text-[13px] font-bold text-ink">{@webhook.name}</p>
          <p class="mt-0.5 text-[11px] text-muted">{row_hint(@webhook, @subscription)}</p>
        </div>

        <button
          :if={is_nil(@subscription) and not is_nil(@webhook.verified_at)}
          id={"attach-#{@webhook.id}"}
          type="button"
          phx-click="attach"
          phx-value-webhook={@webhook.id}
          class="inline-flex min-h-11 shrink-0 items-center gap-1.5 rounded-cta bg-ink px-4 text-[12px] font-bold text-ink-content"
        >
          <.icon name="tabler-plug-connected" class="size-4" /> Ligar
        </button>
        <.link
          :if={is_nil(@subscription) and is_nil(@webhook.verified_at)}
          navigate={~p"/me/webhooks/#{@webhook.id}"}
          class="inline-flex min-h-11 shrink-0 items-center rounded-cta border border-hairline px-4 text-[12px] font-bold text-ink"
        >
          Testar primeiro
        </.link>
      </div>

      <div :if={@subscription} class="mt-3">
        <p class="text-[11px] font-bold text-muted">Avisar quando mudar</p>
        <div class="mt-1.5 grid grid-cols-2 gap-1.5">
          <.toggle_chip
            :for={topic <- Topic.all()}
            on={topic in @subscription.topics}
            click={JS.push("toggle_topic", value: %{webhook: @webhook.id, topic: topic})}
            label_on={topic_label(topic)}
          />
        </div>
        <p class="mt-2 text-[11px] text-muted">Se o rolê for excluído, o aviso sempre vai.</p>

        <div class="mt-3 flex flex-wrap gap-2">
          <button
            id={"toggle-#{@webhook.id}"}
            type="button"
            phx-click="toggle_enabled"
            phx-value-webhook={@webhook.id}
            class="inline-flex min-h-11 items-center gap-1.5 rounded-cta border border-hairline px-4 text-[12px] font-bold text-ink"
          >
            {if @subscription.enabled, do: "Pausar neste rolê", else: "Retomar neste rolê"}
          </button>
          <button
            id={"detach-#{@webhook.id}"}
            type="button"
            phx-click="detach"
            phx-value-webhook={@webhook.id}
            class="inline-flex min-h-11 items-center gap-1.5 rounded-cta border border-danger/30 px-4 text-[12px] font-bold text-danger"
          >
            Desligar
          </button>
        </div>
      </div>
    </li>
    """
  end

  defp topic_label("queue"), do: "Lista"
  defp topic_label("payments"), do: "Pagamentos"
  defp topic_label("status"), do: "Status"
  defp topic_label("details"), do: "Detalhes"

  defp row_hint(%Webhook{} = webhook, nil) do
    case Webhook.status(webhook) do
      :untested -> "Não testado: não dá pra ligar ainda."
      :auto_disabled -> "Desativado por falhas: teste de novo pra ligar."
      _status -> "Não ligado neste rolê."
    end
  end

  defp row_hint(%Webhook{} = webhook, %Subscription{enabled: false}),
    do: "Pausado neste rolê." <> global_hint(webhook)

  defp row_hint(%Webhook{} = webhook, %Subscription{topics: []}),
    do: "Ligado, mas sem nenhum assunto marcado." <> global_hint(webhook)

  defp row_hint(%Webhook{} = webhook, %Subscription{}), do: "Ligado." <> global_hint(webhook)

  defp global_hint(%Webhook{} = webhook) do
    case Webhook.status(webhook) do
      :ready -> ""
      :paused -> " O webhook está pausado em todos os rolês."
      :untested -> " O webhook precisa de um novo teste."
      :auto_disabled -> " O webhook foi desativado por falhas: teste de novo."
    end
  end
end
