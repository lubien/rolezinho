defmodule RolezinhoWeb.OgImage do
  @moduledoc """
  The link-preview card (Open Graph image) for an event page.

  WhatsApp, Telegram and friends fetch the image **anonymously**, and they
  cache it on their own servers, so the card only ever shows what an
  anonymous visitor may see — regardless of who is asking:

    * every event: title, date/time, attendance counts and status;
    * an event without a password: also the price per person;
    * an event with its own password: the same, minus the price, plus a
      lock badge (the shared text gives away nothing more either);
    * an event inside a password-protected group, an archived event or an
      unknown slug: a generic Rolezinho card with nothing about the event
      (SECURITY.md section 3: a locked group renders nothing).

  Names, location and description never reach the card.

  The card is built as SVG and rasterized to PNG with `resvg`, because the
  chat apps do not accept SVG previews. Fonts are the Inter TTFs under
  `priv/og_fonts` — the `.woff2` files the site uses are not loadable here.

  Colors mirror the light-theme tokens in `DESIGN.md` (converted to hex,
  since resvg doesn't parse `oklch`).
  """

  alias Rolezinho.Event
  alias Rolezinho.Event.Cash
  alias Rolezinho.Event.Meta
  alias Rolezinho.Group

  @type card ::
          :generic
          | %{
              title: String.t(),
              when: String.t(),
              filled: non_neg_integer(),
              capacity: non_neg_integer(),
              waiting: non_neg_integer(),
              status: :open | :full | :maybe | :payments_only,
              price: String.t() | nil,
              protected?: boolean(),
              path: String.t()
            }

  # Bump to make WhatsApp/Telegram refetch every preview image (the image URL
  # changes, so their cache misses). `updated_at` in the query string already
  # takes care of per-event changes.
  defp og_version, do: 1

  defp width, do: 1200
  defp height, do: 630
  defp padding, do: 72

  @doc "Width and height of the PNG, for the `og:image:*` meta tags."
  @spec dimensions() :: {pos_integer(), pos_integer()}
  def dimensions, do: {width(), height()}

  @doc """
  Absolute URL of the event's preview image, with a cache-busting `v`
  query string (a manual version plus the event's `updated_at`).
  """
  @spec url(Event.t()) :: String.t()
  def url(%Event{slug: slug, updated_at: updated_at}) do
    stamp = if updated_at, do: DateTime.to_unix(updated_at), else: 0
    RolezinhoWeb.Endpoint.url() <> "/r/#{slug}/og.png?v=#{og_version()}-#{stamp}"
  end

  @doc """
  One-line summary for `og:description`, e.g.
  `"7/18 confirmados · 3 na reserva · Sábado, 14 de dezembro de 2026 · 19:00 (BRT)"`.
  """
  @spec description(Event.t()) :: String.t()
  def description(%Event{} = event) do
    card = build_card(event, nil)

    [count_text(card), waiting_text(card), card.when]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  @doc """
  The data the card shows. `group` is the event's group (or `nil`); a
  password-protected group yields the generic card. Pass `nil` as the event
  for an unknown or archived slug.
  """
  @spec build_card(Event.t() | nil, Group.t() | nil) :: card()
  def build_card(nil, _group), do: :generic

  def build_card(%Event{} = event, %Group{} = group) do
    if Group.password_protected?(group), do: :generic, else: build_card(event, nil)
  end

  def build_card(%Event{} = event, nil) do
    {meta, _header} = Meta.extract(event.header)
    protected? = Event.password_protected?(event)
    wait_list = if event.wait_enabled, do: event.wait_list, else: []

    %{
      title: String.trim(event.title || ""),
      when: Meta.format_when(%{meta | local: nil}),
      filled: Event.filled_main_count(event),
      capacity: max(event.main_capacity, 0),
      waiting: length(wait_list),
      status: status(event),
      price: if(protected?, do: nil, else: Cash.amount_line_text(event)),
      protected?: protected?,
      path: "/r/#{event.slug}"
    }
  end

  defp status(%Event{status: :maybe}), do: :maybe
  defp status(%Event{status: :payments_only}), do: :payments_only

  defp status(%Event{} = event) do
    if event.main_capacity > 0 and Event.main_full?(event), do: :full, else: :open
  end

  @doc "Rasterizes a card to PNG bytes."
  @spec render_png(card()) :: {:ok, binary()} | {:error, term()}
  def render_png(card) do
    case Resvg.svg_string_to_png_buffer(to_svg(card),
           resources_dir: fonts_dir(),
           fontdb: fontdb()
         ) do
      {:ok, bytes} -> {:ok, IO.iodata_to_binary(bytes)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp fonts_dir, do: Application.app_dir(:rolezinho, "priv/og_fonts")

  # Loading the four TTFs costs a few milliseconds; the handle is reusable.
  defp fontdb do
    case :persistent_term.get({__MODULE__, :fontdb}, nil) do
      nil ->
        {:ok, db} = Resvg.init_fontdb(font_dirs: [fonts_dir()], skip_system_fonts: true)
        :persistent_term.put({__MODULE__, :fontdb}, db)
        db

      db ->
        db
    end
  end

  # ---------- SVG ----------

  defp ink, do: "#15130f"
  defp canvas, do: "#ede7de"
  defp surface, do: "#fbf6f1"
  defp tint, do: "#fdecdd"
  defp accent, do: "#f2751f"
  defp accent_ink, do: "#c85d15"
  defp hairline, do: "#cfc6ba"
  defp muted, do: "#696763"
  defp secondary, do: "#59554e"

  @doc "The card as an SVG string. Every user-written value is XML-escaped."
  @spec to_svg(card()) :: String.t()
  def to_svg(:generic) do
    svg([
      ~s|<g transform="translate(#{div(width(), 2) - 80} 120) scale(0.3125)">|,
      app_icon(),
      "</g>",
      text(div(width(), 2), 380, "Rolezinho", size: 96, weight: 800, anchor: "middle"),
      text(div(width(), 2), 450, "O rolê num link só: quem vai, quando e onde.",
        size: 36,
        weight: 600,
        fill: secondary(),
        anchor: "middle"
      ),
      text(div(width(), 2), 520, "Sem cadastro, direto do link.",
        size: 30,
        weight: 500,
        fill: muted(),
        anchor: "middle"
      )
    ])
  end

  def to_svg(%{} = card) do
    {title_lines, title_size} = title_layout(card.title)
    title_line_height = round(title_size * 1.08)
    title_top = 168 + title_size
    title_bottom = title_top + (length(title_lines) - 1) * title_line_height

    svg([
      brand(),
      pills(card),
      title_lines
      |> Enum.with_index()
      |> Enum.map(fn {line, index} ->
        text(padding(), title_top + index * title_line_height, line,
          size: title_size,
          weight: 800,
          spacing: -1.5
        )
      end),
      when_line(card.when, title_bottom + 70),
      stats_panel(card),
      text(padding(), 610, host() <> card.path, size: 24, weight: 500, fill: muted()),
      call_to_action(card)
    ])
  end

  defp svg(children) do
    [
      ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{width()}" height="#{height()}" |,
      ~s|viewBox="0 0 #{width()} #{height()}" font-family="Inter">|,
      ~s|<rect width="100%" height="100%" fill="#{canvas()}"/>|,
      ~s|<rect x="0" y="0" width="#{width()}" height="10" fill="#{accent()}"/>|,
      children,
      "</svg>"
    ]
    |> IO.iodata_to_binary()
  end

  defp brand do
    [
      ~s|<g transform="translate(#{padding()} 52) scale(0.109375)">|,
      app_icon(),
      "</g>",
      text(padding() + 72, 92, "Rolezinho", size: 32, weight: 800)
    ]
  end

  # Right-aligned at the top: the status pill, preceded by the lock badge.
  defp pills(card) do
    {label, background, foreground} = status_pill(card.status)
    status_width = pill_width(label)
    status_x = width() - padding() - status_width

    lock =
      if card.protected? do
        lock_label = "Com senha"
        lock_width = pill_width(lock_label) + 34
        lock_x = status_x - 14 - lock_width

        [
          pill_shape(lock_x, lock_width, ink()),
          icon(:lock, lock_x + 20, 64, 28, "#ffffff"),
          text(lock_x + 56, 90, lock_label, size: 24, weight: 700, fill: "#ffffff")
        ]
      else
        []
      end

    [
      lock,
      pill_shape(status_x, status_width, background),
      text(status_x + 24, 90, label, size: 24, weight: 700, fill: foreground)
    ]
  end

  defp status_pill(:open), do: {"Vagas abertas", tint(), accent_ink()}
  defp status_pill(:full), do: {"Lista cheia", ink(), "#ffffff"}
  defp status_pill(:maybe), do: {Event.maybe_status_label(), "#2a7eff", "#eff6ff"}
  defp status_pill(:payments_only), do: {"Só pagamentos", "#df6f00", "#fdf9e8"}

  defp pill_shape(x, pill_width, fill),
    do: ~s|<rect x="#{x}" y="56" width="#{pill_width}" height="48" rx="24" fill="#{fill}"/>|

  # Inter Bold at 24px averages ~14.5px per character; generous on purpose so
  # the label never touches the pill's edge.
  defp pill_width(label), do: round(String.length(label) * 14.5) + 48

  defp when_line("", _y), do: []

  defp when_line(when_text, y) do
    [
      icon(:calendar, padding(), y - 30, 38, accent_ink()),
      text(padding() + 54, y, when_text, size: 36, weight: 600, fill: secondary())
    ]
  end

  defp stats_panel(card) do
    panel_x = padding()
    panel_y = 408
    panel_width = width() - 2 * padding()
    inner_x = panel_x + 40
    baseline = panel_y + 98

    [
      ~s|<rect x="#{panel_x}" y="#{panel_y}" width="#{panel_width}" height="150" rx="32" |,
      ~s|fill="#{surface()}" stroke="#{hairline()}" stroke-width="2"/>|,
      icon(:users, inner_x, baseline - 48, 48, ink()),
      count_text_svg(card, inner_x + 66, baseline),
      text(width() - padding() - 40, baseline - 12, stats_side_text(card),
        size: 30,
        weight: 600,
        fill: secondary(),
        anchor: "end"
      ),
      progress_bar(card, inner_x, baseline + 22, panel_width - 80)
    ]
  end

  defp count_text_svg(card, x, y) do
    capacity =
      if card.capacity > 0,
        do: ~s|<tspan font-size="56" fill="#{ink()}">/#{card.capacity}</tspan>|,
        else: ""

    [
      ~s|<text x="#{x}" y="#{y}" font-weight="800" letter-spacing="-2">|,
      ~s|<tspan font-size="84" fill="#{accent_ink()}">#{card.filled}</tspan>|,
      capacity,
      ~s|<tspan dx="16" font-size="30" font-weight="600" letter-spacing="0" fill="#{muted()}">|,
      confirmed_label(card.filled),
      "</tspan></text>"
    ]
  end

  defp confirmed_label(1), do: "confirmado"
  defp confirmed_label(_count), do: "confirmados"

  defp stats_side_text(card) do
    [waiting_text(card), if(card.protected?, do: "Detalhes com senha", else: card.price)]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp progress_bar(%{capacity: 0}, _x, _y, _bar_width), do: []

  defp progress_bar(card, x, y, bar_width) do
    filled_width = round(bar_width * min(card.filled / card.capacity, 1.0))
    fill = if card.status == :full, do: ink(), else: accent()

    [
      ~s|<rect x="#{x}" y="#{y}" width="#{bar_width}" height="12" rx="6" fill="#{hairline()}" fill-opacity="0.55"/>|,
      if(filled_width > 0,
        do:
          ~s|<rect x="#{x}" y="#{y}" width="#{max(filled_width, 12)}" height="12" rx="6" fill="#{fill}"/>|,
        else: ""
      )
    ]
  end

  defp call_to_action(%{status: status}) when status in [:open, :maybe],
    do: cta_text("Entra na lista pelo link")

  defp call_to_action(%{status: :full}), do: cta_text("Entra na reserva pelo link")
  defp call_to_action(%{status: :payments_only}), do: []

  defp cta_text(label),
    do:
      text(width() - padding(), 610, label,
        size: 26,
        weight: 700,
        fill: accent_ink(),
        anchor: "end"
      )

  defp count_text(%{capacity: 0} = card), do: "#{card.filled} #{confirmed_label(card.filled)}"
  defp count_text(card), do: "#{card.filled}/#{card.capacity} #{confirmed_label(card.filled)}"

  defp waiting_text(%{waiting: 0}), do: nil
  defp waiting_text(%{waiting: waiting}), do: "#{waiting} na reserva"

  defp host, do: URI.parse(RolezinhoWeb.Endpoint.url()).host

  # resvg doesn't wrap text, so the title is wrapped here by a per-character
  # width estimate (Inter ExtraBold averages ~0.56em). One line at 84px when it
  # fits, else up to two lines at 68px with an ellipsis on overflow.
  defp title_layout(""), do: {["Rolezinho"], 84}

  defp title_layout(title) do
    usable = width() - 2 * padding()

    case wrap(title, chars_per_line(usable, 84)) do
      [line] ->
        {[line], 84}

      _lines ->
        max_chars = chars_per_line(usable, 68)
        {title |> wrap(max_chars) |> clamp_lines(2, max_chars), 68}
    end
  end

  defp chars_per_line(usable, size), do: floor(usable / (size * 0.56))

  defp wrap(text, max_chars) do
    text
    |> String.split(~r/\s+/u, trim: true)
    |> Enum.flat_map(&split_long_word(&1, max_chars))
    |> Enum.reduce([], fn
      word, [] ->
        [word]

      word, [current | done] ->
        candidate = current <> " " <> word

        if String.length(candidate) <= max_chars,
          do: [candidate | done],
          else: [word, current | done]
    end)
    |> Enum.reverse()
  end

  defp split_long_word(word, max_chars) do
    word
    |> String.graphemes()
    |> Enum.chunk_every(max_chars)
    |> Enum.map(&Enum.join/1)
  end

  defp clamp_lines(lines, max, _max_chars) when length(lines) <= max, do: lines

  defp clamp_lines(lines, max, max_chars) do
    {kept, _rest} = Enum.split(lines, max)
    {head, [last]} = Enum.split(kept, -1)
    truncated = last |> String.slice(0, max_chars - 1) |> String.trim_trailing()
    head ++ [truncated <> "…"]
  end

  defp text(x, y, content, opts) do
    anchor = Keyword.get(opts, :anchor, "start")
    fill = Keyword.get(opts, :fill, ink())
    spacing = Keyword.get(opts, :spacing, 0)

    ~s|<text x="#{x}" y="#{y}" font-size="#{opts[:size]}" font-weight="#{opts[:weight]}" | <>
      ~s|letter-spacing="#{spacing}" text-anchor="#{anchor}" fill="#{fill}">#{escape(content)}</text>|
  end

  defp escape(content) do
    content
    |> String.replace(~r/[\x00-\x08\x0B\x0C\x0E-\x1F]/u, "")
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end

  # Tabler outline icons (24x24, stroke-based), inlined because the card is
  # rendered outside the browser and can't use the `<.icon>` component.
  defp icon(name, x, y, size, color) do
    [
      ~s|<g transform="translate(#{x} #{y}) scale(#{size / 24})" fill="none" stroke="#{color}" |,
      ~s|stroke-width="2" stroke-linecap="round" stroke-linejoin="round">|,
      Enum.map(icon_paths(name), &~s|<path d="#{&1}"/>|),
      "</g>"
    ]
  end

  defp icon_paths(:calendar),
    do: [
      "M4 7a2 2 0 0 1 2 -2h12a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2h-12a2 2 0 0 1 -2 -2v-12",
      "M16 3v4",
      "M8 3v4",
      "M4 11h16",
      "M11 15h1",
      "M12 15v3"
    ]

  defp icon_paths(:users),
    do: [
      "M5 7a4 4 0 1 0 8 0a4 4 0 1 0 -8 0",
      "M3 21v-2a4 4 0 0 1 4 -4h4a4 4 0 0 1 4 4v2",
      "M16 3.13a4 4 0 0 1 0 7.75",
      "M21 21v-2a4 4 0 0 0 -3 -3.85"
    ]

  defp icon_paths(:lock),
    do: [
      "M5 13a2 2 0 0 1 2 -2h10a2 2 0 0 1 2 2v6a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-6",
      "M11 16a1 1 0 1 0 2 0a1 1 0 0 0 -2 0",
      "M8 11v-4a4 4 0 1 1 8 0v4"
    ]

  # The shapes of `priv/static/images/app-icon.svg` (512x512 viewBox).
  defp app_icon do
    ~s"""
    <rect width="512" height="512" rx="115" fill="#{ink()}"/>
    <rect x="80" y="120" width="352" height="312" rx="40" fill="#{tint()}"/>
    <rect x="80" y="120" width="352" height="90" rx="40" fill="#{accent()}"/>
    <rect x="80" y="170" width="352" height="40" fill="#{accent()}"/>
    <rect x="150" y="70" width="30" height="90" rx="15" fill="#{ink()}"/>
    <rect x="332" y="70" width="30" height="90" rx="15" fill="#{ink()}"/>
    <g fill="#{ink()}">
    <circle cx="160" cy="270" r="18"/><circle cx="256" cy="270" r="18"/><circle cx="352" cy="270" r="18"/>
    <circle cx="160" cy="342" r="18"/><circle cx="352" cy="342" r="18"/>
    <circle cx="160" cy="414" r="18"/><circle cx="256" cy="414" r="18"/><circle cx="352" cy="414" r="18"/>
    </g>
    <circle cx="256" cy="342" r="24" fill="#{accent()}"/>
    """
  end
end
