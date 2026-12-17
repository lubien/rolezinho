defmodule RolezinhoWeb.HomeLive do
  @moduledoc """
  The listing of open events and public groups.

  Groups sit at the top of the list — they bundle a batch of events under one
  link, so visually representing them separately is what tells someone "that
  is a lot of things, not one thing". Ungrouped events follow.

  Ordered by when they happen, not by when they were created: someone opening
  this screen wants to know what is next, and an event that already passed is
  the least useful thing to put at the top.

  The category filter only appears once there is enough to filter — a row of
  chips above three cards is furniture, not navigation.

  A signed-in viewer can collapse their own rolês into an "ocultos" section
  at the bottom. Cosmetic only: a hidden rolê is still theirs, still
  shareable, just out of the way and unchecked by default in Multi share.
  """
  use RolezinhoWeb, :live_view

  alias Rolezinho.Accounts
  alias Rolezinho.Event
  alias Rolezinho.Events
  alias Rolezinho.Group
  alias Rolezinho.Groups
  alias Rolezinho.MultiShare
  alias RolezinhoWeb.Plugs.Participant
  alias RolezinhoWeb.Components.UI.BottomSheet

  # Below this, scanning the list is faster than filtering it.
  defp filter_threshold, do: 4

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Events.subscribe_home()

    {:ok,
     socket
     |> assign(:page_title, "Rolezinhos")
     |> assign(:category, "all")
     |> assign(:shareable_events, [])
     |> assign(:share_selected, nil)
     |> assign(:share_password?, false)
     |> assign(:share_image?, false)
     |> assign(:show_hidden?, false)
     |> load_events()}
  end

  @impl true
  def handle_info(:home_changed, socket), do: {:noreply, load_events(socket)}

  @impl true
  def handle_event("filter", %{"id" => category}, socket) do
    {:noreply, socket |> assign(:category, category) |> apply_filter()}
  end

  # Ids arrive from the client, so only ids of events the caller has a part
  # in are honored — anything else is dropped before it can reach the
  # text.
  def handle_event("multi_share_toggle", %{"id" => id}, socket) do
    %{share_selected: selected, shareable_events: shareable} = socket.assigns

    selected =
      with {id, ""} <- Integer.parse(id),
           true <- Enum.any?(shareable, &(&1.id == id)) do
        toggle_member(selected, id)
      else
        _ -> selected
      end

    {:noreply, socket |> assign(:share_selected, selected) |> assign_multi_share_text()}
  end

  # Same trust rule as the share toggle: only a rolê the signed-in viewer
  # has a part in can be hidden or brought back.
  def handle_event("toggle_home_hidden", %{"id" => id}, socket) do
    %{current_user_id: user_id, events: events, membership: membership} = socket.assigns

    with true <- is_integer(user_id),
         {id, ""} <- Integer.parse(id),
         true <- Enum.any?(events, &(&1.id == id and not is_nil(membership[&1.id]))) do
      {:noreply, toggle_home_hidden(socket, user_id, id)}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("toggle_show_hidden", _params, socket) do
    {:noreply, assign(socket, :show_hidden?, not socket.assigns.show_hidden?)}
  end

  def handle_event("multi_share_toggle_password", _params, socket) do
    {:noreply,
     socket
     |> assign(:share_password?, not socket.assigns.share_password?)
     |> assign_multi_share_text()}
  end

  def handle_event("multi_share_toggle_image", _params, socket) do
    {:noreply,
     socket
     |> assign(:share_image?, not socket.assigns.share_image?)
     |> assign_multi_share_text()}
  end

  # Hiding unticks the rolê in the share sheet and bringing it back ticks
  # it, so the sheet's default always matches what the home shows.
  defp toggle_home_hidden(socket, user_id, id) do
    %{hidden_ids: hidden, share_selected: selected} = socket.assigns

    {hidden, selected} =
      if MapSet.member?(hidden, id) do
        :ok = Accounts.unhide_home_event(user_id, id)
        {MapSet.delete(hidden, id), MapSet.put(selected, id)}
      else
        {:ok, _} = Accounts.hide_home_event(user_id, id)
        {MapSet.put(hidden, id), MapSet.delete(selected, id)}
      end

    socket
    |> assign(:hidden_ids, hidden)
    |> assign(:share_selected, selected)
    |> apply_filter()
    |> assign_multi_share_text()
  end

  defp load_events(socket) do
    # The public listing plus the viewer's own rolês: created or joined while
    # signed in, or held by this browser's participant/organizer tokens.
    user_id = socket.assigns[:current_user_id]

    device_slugs =
      Enum.uniq(
        Map.keys(socket.assigns[:participants] || %{}) ++
          Map.keys(socket.assigns[:organizer_tokens] || %{})
      )

    events = Events.list_home_for(user_id, device_slugs)
    membership = Participant.memberships(events, socket.assigns)

    listed =
      events
      |> Enum.filter(&listable?(&1, membership[&1.id], socket))
      |> Enum.sort_by(&group_order/1)

    socket
    |> assign(:events, listed)
    |> assign(:membership, membership)
    |> assign(:hidden_ids, Accounts.list_home_hidden_event_ids(user_id))
    # Groups holding a rolê the viewer is part of get the same blue as those
    # rolês' cards. Built from the already-gated list, so a locked group never
    # gains a marker.
    |> assign(
      :member_group_ids,
      for(
        %Event{group_id: id} = event when not is_nil(id) <- listed,
        not is_nil(membership[event.id]),
        into: MapSet.new(),
        do: id
      )
    )
    |> assign(:groups, Groups.list_public())
    |> apply_filter()
    |> load_shareable(listed, membership)
  end

  # Shareable = every rolê the viewer has a part in (organizing, on a list,
  # owing). Built from the already-gated listing, so an event inside a group
  # this viewer can't open never gets its title into the share sheet.
  # Everything not hidden from the home starts selected; on a live refresh
  # the existing selection is kept, minus events that stopped being
  # shareable, plus new ones that are not hidden.
  defp load_shareable(socket, listed, membership) do
    shareable =
      listed
      |> Enum.reject(&is_nil(membership[&1.id]))
      |> Enum.sort_by(&share_order/1)

    ids = MapSet.new(shareable, & &1.id)

    selected =
      merge_selection(
        socket.assigns.share_selected,
        socket.assigns.shareable_events,
        ids,
        socket.assigns.hidden_ids
      )

    socket
    |> assign(:shareable_events, shareable)
    |> assign(:share_selected, selected)
    |> assign(:share_has_password?, Enum.any?(shareable, &Event.password_protected?/1))
    |> assign_multi_share_text()
  end

  # Same order the share text reads in: by date, undated last, then title.
  defp share_order(%Event{starts_at: nil, title: title}), do: {1, 0, title}

  defp share_order(%Event{starts_at: starts_at, title: title}),
    do: {0, DateTime.to_unix(starts_at), title}

  defp merge_selection(nil, _previous, ids, hidden), do: MapSet.difference(ids, hidden)

  defp merge_selection(selected, previous, ids, hidden) do
    new_ids =
      ids
      |> MapSet.difference(MapSet.new(previous, & &1.id))
      |> MapSet.difference(hidden)

    selected |> MapSet.intersection(ids) |> MapSet.union(new_ids)
  end

  defp toggle_member(set, id) do
    if MapSet.member?(set, id), do: MapSet.delete(set, id), else: MapSet.put(set, id)
  end

  defp assign_multi_share_text(socket) do
    %{
      shareable_events: events,
      share_selected: selected,
      share_password?: password?,
      share_image?: image?
    } = socket.assigns

    selected_events = Enum.filter(events, &MapSet.member?(selected, &1.id))

    socket
    |> assign(
      :multi_share_text,
      MultiShare.to_text(selected_events, &event_url/1, include_password: password?)
    )
    |> assign(:multi_share_image_days, image_days(image?, selected_events))
  end

  defp image_days(false, _events), do: []
  defp image_days(true, events), do: MultiShare.to_image_days(events)

  defp app_host, do: URI.parse(RolezinhoWeb.Endpoint.url()).host

  defp event_url(%Event{slug: slug}), do: RolezinhoWeb.Endpoint.url() <> "/r/" <> slug

  # A device slug is only a candidate: without a real membership the event
  # stays off unless it is public anyway. A grouped event also needs its
  # group open to this viewer — a locked group renders nothing, anywhere
  # (SECURITY.md §3).
  defp listable?(%Event{group: %Group{}} = event, member, socket),
    do: not is_nil(member) and group_open?(event, socket)

  defp listable?(%Event{} = event, member, _socket), do: not is_nil(member) or public?(event)

  defp group_open?(%Event{group: %Group{} = group}, socket) do
    group_accessible?(
      group,
      socket.assigns.current_admin?,
      socket.assigns[:unlocked_groups],
      socket.assigns[:current_user_id]
    )
  end

  defp group_open?(%Event{}, _socket), do: true

  # Grouped rolês first, by group name; ungrouped ones after. `sort_by` is
  # stable, so the date order from the query holds inside each bucket.
  defp group_order(%Event{group: %Group{name: name}}), do: {0, String.downcase(name)}
  defp group_order(%Event{}), do: {1, ""}

  defp public?(%Event{} = event),
    do: event.status in Event.open_statuses() and not event.hidden and is_nil(event.group_id)

  # A hidden id only counts while the viewer still has a part in the rolê:
  # a stale row (left the list, lost the token) never hides a public card.
  defp apply_filter(socket) do
    %{events: events, membership: membership, hidden_ids: hidden} = socket.assigns

    {hidden_events, visible} =
      events
      |> filter(socket.assigns.category)
      |> Enum.split_with(&(MapSet.member?(hidden, &1.id) and not is_nil(membership[&1.id])))

    socket
    |> assign(:categories, categories(events))
    |> assign(:visible, visible)
    |> assign(:hidden_visible, hidden_events)
  end

  defp filter(events, "all"), do: events
  defp filter(events, category), do: Enum.filter(events, &(&1.category == category))

  defp categories(events) do
    events
    |> Enum.map(& &1.category)
    |> Enum.reject(&(is_nil(&1) or &1 == ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  # A group is "accessible" to the viewer when they can see its contents
  # without providing the password: admin, no password, creator, or a
  # session-unlock already recorded (persisted unlocks for signed-in users
  # get merged into `:unlocked_groups` upstream in `Plugs.User`).
  defp group_accessible?(group, admin?, unlocked_groups, current_user_id),
    do: Group.accessible?(group, admin?, unlocked_groups || MapSet.new(), current_user_id)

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
      <div id="home" phx-hook=".RecentEvents">
        <header class="flex items-end justify-between gap-4">
          <div class="min-w-0">
            <h1 class="text-2xl font-extrabold tracking-tight">Rolezinhos</h1>
            <p class="mt-0.5 text-[13px] text-muted">Os rolês abertos por aqui</p>
          </div>
          <div class="flex shrink-0 items-center gap-1.5">
            <button
              :if={@shareable_events != []}
              id="multi-share-btn"
              type="button"
              phx-click={BottomSheet.show("multi-share-sheet")}
              class="grid size-11 place-items-center rounded-full bg-ink/[0.06] text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
              aria-label="Compartilhar seus rolezinhos"
            >
              <.icon name="tabler-share" class="size-[18px]" />
            </button>
            <.link
              navigate={~p"/g/criar"}
              class="grid size-11 place-items-center rounded-full bg-ink/[0.06] text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
              aria-label="Criar grupo"
            >
              <.icon name="tabler-users-group" class="size-5" />
            </.link>
            <.link
              navigate={~p"/criar"}
              class="grid size-11 place-items-center rounded-full bg-ink text-ink-content shadow-cta focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
              aria-label="Criar rolezinho"
            >
              <.icon name="tabler-plus" class="size-5" />
            </.link>
          </div>
        </header>

        <section
          :if={is_nil(@current_user)}
          id="home-sign-in-prompt"
          class="mt-4 flex items-center gap-3 rounded-card border border-hairline bg-base-100 p-3.5"
        >
          <.icon name="tabler-user-circle" class="size-6 shrink-0 text-info" />
          <p class="min-w-0 flex-1 text-[13px] leading-snug">
            Faça login para acompanhar seus rolezinhos facilmente
          </p>
          <.action_button
            id="home-sign-in-btn"
            navigate={~p"/entrar?#{[return_to: "/"]}"}
            full_width={false}
            class="shrink-0"
          >
            Entrar
          </.action_button>
        </section>

        <ul
          :if={@groups != []}
          id="group-list"
          class="mt-4 grid grid-cols-1 gap-2.5 md:grid-cols-2 xl:grid-cols-3"
        >
          <li :for={group <- @groups}>
            <.link
              navigate={~p"/g/#{group.slug}"}
              class="flex items-center gap-3 rounded-card border border-hairline bg-base-100 p-4 shadow-card transition-transform active:scale-[.99]"
            >
              <div class={[
                "grid size-11 shrink-0 place-items-center rounded-[14px]",
                if(MapSet.member?(@member_group_ids, group.id),
                  do: "bg-info text-info-content",
                  else: "bg-accent text-accent-content"
                )
              ]}>
                <.icon name="tabler-users-group" class="size-5" />
              </div>
              <div class="min-w-0 flex-1">
                <p class="truncate text-[15px] font-extrabold tracking-tight">{group.name}</p>
                <p class="mt-0.5 truncate text-[11px] text-muted">
                  <span class="font-mono">/g/{group.slug}</span>
                  <!--
                    A password-protected group carries a live status on the
                    home listing: the same viewer sees "com senha" (neutral)
                    when they cannot open it and "com acesso" (success tone)
                    when they can. Admin, creator or session-unlocked all
                    count as "have access" via `Group.accessible?/4`.
                  -->
                  <span
                    :if={
                      Group.password_protected?(group) and
                        not group_accessible?(
                          group,
                          @current_admin?,
                          @unlocked_groups,
                          @current_user_id
                        )
                    }
                    class="ml-1.5"
                  >· com senha</span>
                  <span
                    :if={
                      Group.password_protected?(group) and
                        group_accessible?(
                          group,
                          @current_admin?,
                          @unlocked_groups,
                          @current_user_id
                        )
                    }
                    class={[
                      "ml-1.5",
                      if(MapSet.member?(@member_group_ids, group.id),
                        do: "text-info",
                        else: "text-success"
                      )
                    ]}
                  >· com acesso</span>
                </p>
              </div>
              <.icon name="tabler-chevron-right" class="size-4 shrink-0 text-ink/30" />
            </.link>
          </li>
        </ul>

        <.filter_chips
          :if={length(@events) >= filter_threshold() and @categories != []}
          value={@category}
          on_select="filter"
          class="mt-4"
        >
          <:chip id="all" label="Todos" />
          <:chip :for={category <- @categories} id={category} label={category} />
        </.filter_chips>

        <.empty_state
          :if={@visible == [] and @hidden_visible == [] and @groups == []}
          icon="tabler-diamond"
          title={empty_title(@category)}
          class="mt-6"
        >
          {empty_body(@category)}
        </.empty_state>

        <ul
          :if={@visible != []}
          id="event-list"
          class="mt-4 grid grid-cols-1 gap-2.5 md:grid-cols-2 xl:grid-cols-3"
        >
          <li :for={event <- @visible} id={"home-event-#{event.id}"}>
            <.home_card
              event={event}
              member={@membership[event.id]}
              can_hide?={not is_nil(@current_user_id)}
              hidden?={false}
            />
          </li>
        </ul>

        <section :if={@hidden_visible != []} id="home-hidden" class="mt-6">
          <button
            id="home-hidden-toggle"
            type="button"
            phx-click="toggle_show_hidden"
            aria-expanded={to_string(@show_hidden?)}
            aria-controls="hidden-event-list"
            class="flex min-h-11 w-full items-center gap-3 rounded-row text-muted focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
          >
            <span class="h-px flex-1 bg-hairline" aria-hidden="true"></span>
            <span class="inline-flex shrink-0 items-center gap-1 text-xs font-semibold">
              {hidden_label(length(@hidden_visible))}
              <.icon
                name={if(@show_hidden?, do: "tabler-chevron-up", else: "tabler-chevron-down")}
                class="size-3.5"
              />
            </span>
            <span class="h-px flex-1 bg-hairline" aria-hidden="true"></span>
          </button>

          <ul
            :if={@show_hidden?}
            id="hidden-event-list"
            class="mt-3 grid grid-cols-1 gap-2.5 md:grid-cols-2 xl:grid-cols-3"
          >
            <li :for={event <- @hidden_visible} id={"home-hidden-event-#{event.id}"}>
              <.home_card
                event={event}
                member={@membership[event.id]}
                can_hide?={not is_nil(@current_user_id)}
                hidden?={true}
              />
            </li>
          </ul>
        </section>

        <footer
          id="home-footer"
          class="mt-10 flex flex-wrap items-center justify-center gap-x-4 border-t border-hairline pt-4 text-[13px] text-muted"
        >
          <a
            id="footer-repo"
            href="https://github.com/lubien/rolezinho"
            target="_blank"
            rel="noopener"
            class="inline-flex items-center gap-1.5 py-3 hover:text-ink"
          >
            <.icon name="tabler-brand-github" class="size-4" /> Código no GitHub
          </a>
          <span>
            Feito por
            <a
              id="footer-author"
              href="https://lubien.dev"
              target="_blank"
              rel="noopener"
              class="py-3 font-semibold hover:text-ink"
            >lubien</a>
          </span>
          <.link id="footer-changelog" navigate={~p"/novidades"} class="py-3 hover:text-ink">
            Novidades
          </.link>
          <a
            id="footer-developers"
            href={~p"/docs"}
            class="inline-flex items-center gap-1.5 py-3 hover:text-ink"
          >
            <.icon name="tabler-code" class="size-4" /> Para devs
          </a>
        </footer>
      </div>

      <.bottom_sheet
        :if={@shareable_events != []}
        id="multi-share-sheet"
        title="Mandar seus rolezinhos"
      >
        <ul id="multi-share-list" class="max-h-56 space-y-1 overflow-y-auto">
          <li :for={event <- @shareable_events}>
            <label class="flex min-h-11 items-center gap-2.5 rounded-row px-2 py-1.5 active:bg-ink/[0.04]">
              <input
                id={"multi-share-event-#{event.id}"}
                type="checkbox"
                class={checkbox_class()}
                phx-click="multi_share_toggle"
                phx-value-id={event.id}
                checked={MapSet.member?(@share_selected, event.id)}
              />
              <span class="min-w-0 flex-1 truncate text-[13px] font-semibold">{event.title}</span>
              <.icon
                :if={Event.password_protected?(event)}
                name="tabler-lock"
                class="size-3.5 shrink-0 text-muted"
              />
              <span :if={when_text(event)} class="shrink-0 text-[11px] text-muted">
                {when_text(event)}
              </span>
            </label>
          </li>
        </ul>

        <label class="mt-3 flex items-center gap-2.5 rounded-row bg-tint px-3 py-2.5">
          <input
            id="multi-share-image-toggle"
            type="checkbox"
            class={checkbox_class()}
            phx-click="multi_share_toggle_image"
            checked={@share_image?}
          />
          <span class="text-xs font-semibold">Gerar imagem</span>
        </label>

        <label
          :if={@share_has_password? and not @share_image?}
          class="mt-2 flex items-center gap-2.5 rounded-row bg-tint px-3 py-2.5"
        >
          <input
            id="multi-share-password-toggle"
            type="checkbox"
            class={checkbox_class()}
            phx-click="multi_share_toggle_password"
            checked={@share_password?}
          />
          <span class="text-xs font-semibold">Incluir as senhas no texto</span>
        </label>

        <.share_preview :if={not @share_image?} text={@multi_share_text} class="mt-3" />

        <%!-- The image never carries passwords: it is meant for public posts. --%>
        <div
          :if={@share_image?}
          id="multi-share-image"
          phx-hook="ShareImage"
          data-image={Jason.encode!(@multi_share_image_days)}
          data-host={app_host()}
          class="mt-3"
        >
          <canvas
            id="multi-share-image-canvas"
            phx-update="ignore"
            role="img"
            aria-label="Prévia da imagem com seus rolezinhos"
            class="mx-auto block h-auto max-h-[28rem] w-auto max-w-full rounded-cta border border-ink/8 bg-canvas"
          />
        </div>

        <:actions :if={@share_image?}>
          <button
            id="multi-share-image-download-btn"
            type="button"
            data-share-image-action="download"
            data-target="multi-share-image"
            class="flex-1 rounded-row bg-ink/[0.06] py-3 text-xs font-bold text-ink"
          >
            Baixar
          </button>
          <button
            id="multi-share-image-share-btn"
            type="button"
            data-share-image-action="share"
            data-target="multi-share-image"
            class="flex-1 rounded-row bg-ink py-3 text-xs font-bold text-ink-content"
          >
            Compartilhar
          </button>
        </:actions>

        <:actions :if={not @share_image?}>
          <button
            id="multi-share-copy-btn"
            type="button"
            phx-hook=".CopyText"
            data-text={@multi_share_text}
            data-copied-label="Copiado!"
            class="flex-1 rounded-row bg-ink/[0.06] py-3 text-xs font-bold text-ink"
          >
            Copiar
          </button>
          <button
            id="multi-share-share-btn"
            type="button"
            phx-hook=".ShareText"
            data-title="Rolezinhos ativos"
            data-text={@multi_share_text}
            class="flex-1 rounded-row bg-ink py-3 text-xs font-bold text-ink-content"
          >
            Compartilhar
          </button>
        </:actions>
      </.bottom_sheet>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyText">
        export default {
          mounted() {
            this.el.addEventListener("click", async () => {
              const done = this.el.dataset.copiedLabel || "Copiado!"
              try {
                await navigator.clipboard.writeText(this.el.dataset.text || "")
                this.flash(done)
              } catch (_) {
                this.flash("Não deu pra copiar")
              }
            })
          },
          flash(msg) {
            const original = this.el.innerHTML
            this.el.innerText = msg
            setTimeout(() => { this.el.innerHTML = original }, 1500)
          }
        }
      </script>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".ShareText">
        export default {
          mounted() {
            this.el.addEventListener("click", async () => {
              const title = this.el.dataset.title || "Rolezinho"
              const text = this.el.dataset.text || ""
              if (navigator.share) {
                try { await navigator.share({ title, text }) } catch (_) {}
              } else {
                try {
                  await navigator.clipboard.writeText(text)
                  const original = this.el.innerHTML
                  this.el.innerText = "Copiado!"
                  setTimeout(() => { this.el.innerHTML = original }, 1500)
                } catch (_) {}
              }
            })
          }
        }
      </script>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".RecentEvents">
        const KEY = "rolezinho:recent"

        export default {
          mounted() {
            // The listing shows what is open; this remembers what *this* device
            // has opened, which is the only history the app keeps. Slugs only —
            // titles and counts would go stale, and the server already has them.
            try {
              const seen = JSON.parse(localStorage.getItem(KEY) || "[]")
              if (!Array.isArray(seen)) localStorage.removeItem(KEY)
            } catch (_) { }
          }
        }
      </script>
    </Layouts.app>
    """
  end

  attr :event, Event, required: true
  attr :member, :atom, default: nil
  attr :can_hide?, :boolean, required: true
  attr :hidden?, :boolean, required: true

  # Only members get the hide control, and only when signed in: the choice
  # is stored per account (anonymous viewers have nowhere to keep it).
  defp home_card(assigns) do
    ~H"""
    <.role_card
      title={@event.title}
      when_text={when_text(@event)}
      category={@event.category}
      status={status_for(@event)}
      status_hint={status_hint(@event)}
      hidden?={@event.hidden}
      filled={filled_count(@event)}
      capacity={@event.main_capacity}
      names={attendee_names(@event)}
      member={@member}
      group_name={@event.group && @event.group.name}
      navigate={~p"/r/#{@event.slug}"}
    >
      <:action :if={@can_hide? and not is_nil(@member)}>
        <.icon_button
          id={"home-hide-btn-#{@event.id}"}
          name={if(@hidden?, do: "tabler-eye", else: "tabler-eye-off")}
          label={if(@hidden?, do: "Mostrar na home", else: "Ocultar da home")}
          phx-click="toggle_home_hidden"
          phx-value-id={@event.id}
        />
      </:action>
    </.role_card>
    """
  end

  defp hidden_label(1), do: "E mais 1 rolezinho oculto"
  defp hidden_label(count), do: "E mais #{count} rolezinhos ocultos"

  defp empty_title("all"), do: "Nenhum rolê por aqui"
  defp empty_title(_), do: "Nada nessa categoria"

  # Anyone can create now, so the empty state invites rather than explains the
  # wait.
  defp empty_body("all"), do: "Cria o primeiro e manda o link no grupo."
  defp empty_body(_category), do: "Tenta outra categoria."

  defp status_for(%Event{status: :payments_only}), do: "payments_only"
  defp status_for(%Event{status: :done}), do: "done"
  defp status_for(%Event{status: :maybe}), do: "maybe"

  defp status_for(%Event{} = event) do
    if Event.main_full?(event), do: "full", else: "open"
  end

  # The tooltip explaining what "Averiguando Resenha" means. Only the
  # tentative status carries one — the other pills speak for themselves
  # ("Vagas abertas", "Lista cheia") and don't need a hover.
  defp status_hint(%Event{status: :maybe}), do: Event.maybe_status_hint()
  defp status_hint(%Event{}), do: nil

  defp when_text(%Event{starts_at: nil}), do: nil

  # Stored in UTC, read in Brasília: rendering the raw timestamp turns a 21h
  # event into "00h" of the following day, which is the wrong day and the wrong
  # hour to whoever is deciding whether to go.
  defp when_text(%Event{starts_at: starts_at}) do
    starts_at
    |> DateTime.add(-3 * 3600, :second)
    |> Calendar.strftime("%d/%m · %Hh")
  end

  defp filled_count(%Event{main_list: list}) do
    Enum.count(list, &(String.trim(&1.name) != ""))
  end

  defp attendee_names(%Event{main_list: list}) do
    list
    |> Enum.map(&String.trim(&1.name))
    |> Enum.reject(&(&1 == ""))
  end
end
