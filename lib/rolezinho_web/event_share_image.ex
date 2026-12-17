defmodule RolezinhoWeb.EventShareImage do
  @moduledoc """
  The lineup image of a single event, drawn on the server and served at
  `/r/<slug>.jpg`. It shows the data from `Rolezinho.EventShare.to_image/1`:
  facts up top, then a board of numbered tiles (3 per row) for the main list
  and the reserves.

  The layout mirrors the canvas drawing in
  `assets/js/hooks/event_share_image.js` (the share sheet's "Gerar imagem"):
  1080 wide, 4:5 (1350) when the board fits, else 9:16 (1920). resvg does not
  measure text, so ellipsizing works from a per-character width estimate.

  `render_locked_jpeg/0` is the small card answered when the event's
  password is missing or wrong. It says nothing about the event.
  """

  import RolezinhoWeb.ImagePalette

  alias Rolezinho.EventShare
  alias RolezinhoWeb.SvgRaster

  @doc "Rasterizes the lineup image to JPEG bytes."
  @spec render_jpeg(EventShare.image()) :: {:ok, binary()} | {:error, term()}
  def render_jpeg(image), do: image |> to_svg() |> SvgRaster.to_jpeg()

  @doc "Rasterizes the password-required card to JPEG bytes."
  @spec render_locked_jpeg() :: {:ok, binary()} | {:error, term()}
  def render_locked_jpeg, do: locked_svg() |> SvgRaster.to_jpeg()

  defp width, do: 1080
  defp pad, do: 80
  defp inner, do: width() - 2 * pad()
  defp heights, do: [1350, 1920]
  defp cols, do: 3
  defp gap, do: 16
  defp tile_w, do: (inner() - gap() * (cols() - 1)) / cols()
  defp tile_h, do: 84
  defp fact_h, do: 118
  defp section_h, do: 56
  defp section_gap, do: 36
  defp more_h, do: 64
  defp footer_h, do: 120
  defp tag_h, do: 40
  defp title_h, do: 104

  # ---------- Lineup ----------

  @doc "The lineup image as an SVG string. Every user-written value is XML-escaped."
  @spec to_svg(EventShare.image()) :: String.t()
  def to_svg(image) do
    needed = pad() + content_height(image) + footer_h()
    height = Enum.find(heights(), List.last(heights()), &(&1 >= needed))
    top = pad() + max(0, (height - needed) / 2)

    {tag, top} = tag(image.tag, top)
    title = title(image.title, top)
    top = top + title_h() + section_gap()

    {facts, top} = facts(facts_of(image), top)
    top = top + section_gap()

    confirmed = label("Confirmados", pad(), top + 34, inner(), ink())
    {main_board, top} = board(image.main, top + section_h(), false)

    {wait, top} = wait_section(image, top)

    [
      document_open(width(), height),
      background(height),
      tag,
      title,
      facts,
      confirmed,
      main_board,
      wait,
      more(image.more, top),
      link(image.slug, height),
      "</svg>"
    ]
    |> IO.iodata_to_binary()
  end

  defp tiles_height(count) do
    rows = ceil(count / cols())
    if rows > 0, do: rows * tile_h() + (rows - 1) * gap(), else: 0
  end

  defp facts_of(image) do
    [
      image.when && %{label: "Quando", value: image.when, highlight: false},
      image.place && %{label: "Onde", value: image.place, highlight: false},
      image.price && %{label: "Valor", value: image.price, highlight: false},
      %{label: "Vagas", value: image.spots, highlight: image.full}
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp content_height(image) do
    fact_rows = ceil(length(facts_of(image)) / 2)

    Enum.sum([
      if(image.tag, do: tag_h(), else: 0),
      title_h() + section_gap(),
      fact_rows * fact_h() + (fact_rows - 1) * gap(),
      section_gap() + section_h() + tiles_height(length(image.main)),
      if(image.wait != [],
        do: section_gap() + section_h() + tiles_height(length(image.wait)),
        else: 0
      ),
      if(image.more, do: more_h(), else: 0)
    ])
  end

  defp tag(nil, top), do: {[], top}
  defp tag(tag, top), do: {label(tag, pad(), top + 26, inner(), accent_ink()), top + tag_h()}

  # The canvas shrinks the title from 96px down to 60px until it fits, then
  # ellipsizes. Inter has no 900 weight under priv/og_fonts; 800 stands in.
  defp title(title, top) do
    size =
      Enum.find(96..60//-4, 60, fn size -> text_width(title, size, 800, -3) <= inner() end)

    text(pad(), top + 80, ellipsize(title, size, inner(), 800, -3),
      size: size,
      weight: 800,
      spacing: -3
    )
  end

  defp label(content, x, y, max_width, fill) do
    upcased = String.upcase(content)

    text(x, y, ellipsize(upcased, 22, max_width, 800, 2),
      size: 22,
      weight: 800,
      spacing: 2,
      fill: fill
    )
  end

  defp facts(items, top) do
    fact_w = (inner() - gap()) / 2

    shapes =
      items
      |> Enum.with_index()
      |> Enum.map(fn {item, index} ->
        x = pad() + rem(index, 2) * (fact_w + gap())
        y = top + div(index, 2) * (fact_h() + gap())

        [
          card(x, y, fact_w, fact_h(), 24, surface()),
          label(item.label, x + 28, y + 44, fact_w - 56, muted()),
          text(x + 28, y + 90, ellipsize(item.value, 34, fact_w - 56, 800, 0),
            size: 34,
            weight: 800,
            fill: if(item.highlight, do: accent_ink(), else: ink())
          )
        ]
      end)

    rows = ceil(length(items) / 2)
    {shapes, top + rows * fact_h() + (rows - 1) * gap()}
  end

  defp wait_section(%{wait: []}, top), do: {[], top}

  defp wait_section(image, top) do
    top = top + section_gap()
    heading = label(image.wait_label, pad(), top + 34, inner(), ink())
    {tiles, top} = board(image.wait, top + section_h(), true)
    {[heading, tiles], top}
  end

  defp board(slots, top, reserve?) do
    tiles =
      slots
      |> Enum.with_index()
      |> Enum.map(fn {slot, index} ->
        x = pad() + rem(index, cols()) * (tile_w() + gap())
        y = top + div(index, cols()) * (tile_h() + gap())
        tile(slot, number(index, reserve?), x, y, reserve?)
      end)

    {tiles, top + tiles_height(length(slots))}
  end

  defp number(index, true = _reserve?), do: "R#{index + 1}"

  defp number(index, false),
    do: index |> Kernel.+(1) |> Integer.to_string() |> String.pad_leading(2, "0")

  # A filled tile: number, name, and a check when paid. An open slot (name
  # nil) is a dashed outline carrying only its number.
  defp tile(%{name: nil}, number, x, y, _reserve?) do
    [
      ~s|<rect x="#{x + 1.5}" y="#{y + 1.5}" width="#{tile_w() - 3}" height="#{tile_h() - 3}" |,
      ~s|rx="18" fill="none" stroke="#{hairline()}" stroke-width="3" stroke-dasharray="10 8"/>|,
      tile_number(number, x, y, hairline())
    ]
  end

  defp tile(%{name: name, paid: paid}, number, x, y, reserve?) do
    number_w = 2 * 26 * 0.62 + 14
    check_w = if paid, do: 44, else: 0
    name_max = tile_w() - 40 - number_w - check_w

    [
      card(x, y, tile_w(), tile_h(), 18, if(reserve?, do: tint(), else: surface())),
      tile_number(number, x, y, accent_ink()),
      text(x + 20 + number_w, middle(y, 28), ellipsize(name, 28, name_max, 700, 0),
        size: 28,
        weight: 700
      ),
      if(paid, do: check(x + tile_w() - 34, y + tile_h() / 2), else: [])
    ]
  end

  defp tile_number(number, x, y, fill),
    do: text(x + 20, middle(y, 26), number, size: 26, weight: 800, fill: fill)

  # Baseline that centers a line of Inter of `size` px vertically in a tile.
  defp middle(y, size), do: y + tile_h() / 2 + size * 0.36

  defp check(cx, cy) do
    [
      ~s|<circle cx="#{cx}" cy="#{cy}" r="17" fill="#{accent()}"/>|,
      ~s|<polyline points="#{cx - 8},#{cy + 1} #{cx - 2},#{cy + 7} #{cx + 9},#{cy - 6}" |,
      ~s|fill="none" stroke="#{accent_content()}" stroke-width="4" |,
      ~s|stroke-linecap="round" stroke-linejoin="round"/>|
    ]
  end

  defp more(nil, _top), do: []

  defp more(content, top),
    do:
      text(width() / 2, top + 50, content, size: 30, weight: 700, fill: muted(), anchor: "middle")

  defp link(slug, height) do
    [
      ~s|<text x="#{width() / 2}" y="#{height - 60}" font-size="28" text-anchor="middle">|,
      ~s|<tspan font-weight="600" fill="#{muted()}">#{SvgRaster.escape(host() <> "/r/")}</tspan>|,
      ~s|<tspan font-weight="800" fill="#{ink()}">#{SvgRaster.escape(slug)}</tspan>|,
      "</text>"
    ]
  end

  defp host, do: URI.parse(RolezinhoWeb.Endpoint.url()).host

  # ---------- Locked ----------

  defp locked_width, do: 800
  defp locked_height, do: 420

  defp locked_svg do
    cx = locked_width() / 2

    [
      document_open(locked_width(), locked_height()),
      ~s|<rect width="100%" height="100%" fill="#{canvas()}"/>|,
      ~s|<circle cx="#{cx}" cy="130" r="56" fill="#{tint()}"/>|,
      ~s|<g fill="none" stroke="#{accent_ink()}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round">|,
      ~s|<rect x="#{cx - 26}" y="122" width="52" height="40" rx="8"/>|,
      ~s|<path d="M#{cx - 15} 122v-14a15 15 0 0 1 30 0v14"/>|,
      "</g>",
      text(cx, 252, "Rolezinho protegido por senha", size: 38, weight: 800, anchor: "middle"),
      text(cx, 302, "Adicione ?password=... ao link da imagem",
        size: 26,
        weight: 600,
        fill: muted(),
        anchor: "middle"
      ),
      text(cx, 376, host(), size: 22, weight: 600, fill: accent_ink(), anchor: "middle"),
      "</svg>"
    ]
    |> IO.iodata_to_binary()
  end

  # ---------- SVG primitives ----------

  defp document_open(svg_width, svg_height) do
    [
      ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{svg_width}" height="#{svg_height}" |,
      ~s|viewBox="0 0 #{svg_width} #{svg_height}" font-family="Inter">|,
      "<defs>",
      ~s|<filter id="shadow" x="-20%" y="-30%" width="140%" height="180%">|,
      ~s|<feDropShadow dx="0" dy="8" stdDeviation="12" flood-color="#{ink()}" flood-opacity="0.10"/>|,
      "</filter>",
      ~s|<radialGradient id="glow" cx="#{width() - 60}" cy="40" r="520" gradientUnits="userSpaceOnUse">|,
      ~s|<stop offset="0" stop-color="#{accent()}" stop-opacity="0.22"/>|,
      ~s|<stop offset="1" stop-color="#{accent()}" stop-opacity="0"/>|,
      "</radialGradient>",
      "</defs>"
    ]
  end

  defp background(height) do
    [
      ~s|<rect width="#{width()}" height="#{height}" fill="#{canvas()}"/>|,
      ~s|<rect width="#{width()}" height="#{height}" fill="url(#glow)"/>|
    ]
  end

  defp card(x, y, card_w, card_h, radius, fill) do
    ~s|<rect x="#{x}" y="#{y}" width="#{card_w}" height="#{card_h}" rx="#{radius}" | <>
      ~s|fill="#{fill}" filter="url(#shadow)"/>|
  end

  defp text(x, y, content, opts) do
    anchor = Keyword.get(opts, :anchor, "start")
    fill = Keyword.get(opts, :fill, ink())
    spacing = Keyword.get(opts, :spacing, 0)

    ~s|<text x="#{x}" y="#{y}" font-size="#{opts[:size]}" font-weight="#{opts[:weight]}" | <>
      ~s|letter-spacing="#{spacing}" text-anchor="#{anchor}" fill="#{fill}">| <>
      ~s|#{SvgRaster.escape(content)}</text>|
  end

  # resvg does not measure text, so widths are estimated from Inter Bold's
  # advance widths per class of character (in em), scaled up for ExtraBold.
  defp text_width(content, size, weight, spacing) do
    graphemes = String.graphemes(content)
    em = graphemes |> Enum.map(&char_em/1) |> Enum.sum()
    em * size * weight_scale(weight) + spacing * length(graphemes)
  end

  defp weight_scale(800), do: 1.04
  defp weight_scale(700), do: 1.0

  defp char_em(grapheme) do
    base = grapheme |> :unicode.characters_to_nfd_binary() |> String.first()

    cond do
      base in ~w(i l j I . , : ; ' ! | ·) -> 0.28
      base == " " -> 0.26
      base in ~w(t f r - \( \)) -> 0.38
      base in ~w(m w) -> 0.86
      base in ~w(M W) -> 0.92
      base == "…" -> 0.8
      base =~ ~r/^[0-9]$/ -> 0.62
      base =~ ~r/^\p{Lu}$/u -> 0.70
      true -> 0.58
    end
  end

  defp ellipsize(content, size, max_width, weight, spacing) do
    if text_width(content, size, weight, spacing) <= max_width do
      content
    else
      ellipsis_w = text_width("…", size, weight, spacing)

      content
      |> String.graphemes()
      |> Enum.reduce_while({"", 0}, fn grapheme, {kept, used} ->
        grapheme_w = text_width(grapheme, size, weight, spacing)

        if used + grapheme_w + ellipsis_w <= max_width,
          do: {:cont, {kept <> grapheme, used + grapheme_w}},
          else: {:halt, {kept, used}}
      end)
      |> elem(0)
      |> String.trim_trailing()
      |> Kernel.<>("…")
    end
  end
end
