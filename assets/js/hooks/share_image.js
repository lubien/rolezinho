import { drawEventShareImage } from "./event_share_image"

// Draws a share image onto a <canvas> and shares or downloads it.
//
// The element carrying the hook holds the data in attributes:
//   data-kind  — "multi" (default) or "event"
//   data-image — JSON: for "multi", the days from
//                `Rolezinho.MultiShare.to_image_days/1`; for "event", the map
//                from `Rolezinho.EventShare.to_image/1`
//   data-host  — the app's host, printed in the image
//
// It renders a <canvas> child (preview) and listens for clicks on buttons with
// `data-share-image-action="share" | "download"` anywhere in the document whose
// `data-target` points at the hook element's id.
//
// The image is always in the light theme, whatever the app's current theme:
// a shared post should look the same for everyone. Canvas can't read Tailwind
// classes, and in dark mode the CSS variables resolve to the dark values, so
// the light palette is mirrored below.
// Paired source: the `colors` frontmatter in DESIGN.md (light theme).
export const PALETTE = {
  bg: "oklch(93.02% 0.0137 78.26)", // canvas
  card: "oklch(97.56% 0.0085 67.73)", // surface
  ink: "oklch(18.76% 0.0085 84.57)", // ink
  muted: "oklch(51.5% 0.0072 84.57)", // muted
  hairline: "oklch(83.05% 0.0193 75.3)", // hairline
  accent: "oklch(69.81% 0.1771 48.76)", // accent
  accentInk: "oklch(60.1% 0.1558 47.88)", // accent-ink
  accentContent: "oklch(100% 0 0)", // accent-content
  tint: "oklch(95.26% 0.0272 63.96)", // tint
  shadow: "oklch(18.76% 0.0085 84.57 / 0.10)",
  glow: "oklch(69.81% 0.1771 48.76 / 0.22)",
  glowEnd: "oklch(69.81% 0.1771 48.76 / 0)",
}

export const WIDTH = 1080
// 4:5 (feed post) when the list fits; 9:16 (story) when it doesn't.
const HEIGHTS = [1350, 1920]
export const PAD = 80
const LIST_TOP = PAD + 320
const FOOTER_H = 120
const HEART = "M12 21s-7.5-4.6-10-9.3C.3 8.4 2 4 6.2 4c2.4 0 3.9 1.4 5.8 3.5C13.9 5.4 15.4 4 17.8 4 22 4 23.7 8.4 22 11.7 19.5 16.4 12 21 12 21z"

let logoPath = null

export async function loadLogo() {
  if (logoPath) return logoPath
  try {
    const svg = await (await fetch("/images/logo.svg")).text()
    const d = new DOMParser().parseFromString(svg, "image/svg+xml").querySelector("path")?.getAttribute("d")
    if (d) logoPath = new Path2D(d)
  } catch (_) { }
  return logoPath
}

export async function loadFonts() {
  await Promise.all(["400", "600", "700", "800"].map(w => document.fonts.load(`${w} 40px Inter`)))
}

export const font = (weight, px) => `${weight} ${Math.round(px)}px Inter, ui-sans-serif, system-ui, sans-serif`

export function ellipsize(ctx, text, maxWidth) {
  if (ctx.measureText(text).width <= maxWidth) return text
  let cut = text
  while (cut.length > 1 && ctx.measureText(cut + "…").width > maxWidth) cut = cut.slice(0, -1)
  return cut.trimEnd() + "…"
}

export function pill(ctx, x, y, w, h) {
  ctx.beginPath()
  ctx.roundRect(x, y, w, h, h / 2)
  ctx.fill()
}

function drawHeader(ctx, host, logo) {
  if (logo) {
    ctx.save()
    ctx.translate(PAD, PAD + 4)
    ctx.scale(1.9, 1.9)
    ctx.fillStyle = PALETTE.accent
    ctx.fill(logo)
    ctx.restore()
  }

  ctx.fillStyle = PALETTE.ink
  ctx.font = font(800, 112)
  ctx.letterSpacing = "-3px"
  ctx.fillText("Rolezinhos", PAD, PAD + 210)
  ctx.letterSpacing = "0px"

  ctx.fillStyle = PALETTE.accentInk
  ctx.font = font(600, 34)
  ctx.fillText(host, PAD + 4, PAD + 262)
}

function countPill(ctx, row, { mid, right, scale, size, height }) {
  const full = row.total > 0 && row.count >= row.total
  ctx.font = font(800, size * scale)
  const text = `${row.count}/${row.total}`
  const w = ctx.measureText(text).width + 40 * scale
  const h = height * scale
  const x = right - w
  ctx.fillStyle = full ? PALETTE.accent : PALETTE.tint
  pill(ctx, x, mid - h / 2, w, h)
  ctx.fillStyle = full ? PALETTE.accentContent : PALETTE.accentInk
  ctx.textAlign = "center"
  ctx.textBaseline = "middle"
  ctx.fillText(text, x + w / 2, mid + 2 * scale)
  ctx.textAlign = "left"
  ctx.textBaseline = "alphabetic"
  return x
}

function drawTag(ctx, tag, x, y, maxWidth, scale) {
  ctx.fillStyle = PALETTE.accentInk
  ctx.font = font(700, 20 * scale)
  ctx.letterSpacing = "1.5px"
  ctx.fillText(ellipsize(ctx, tag.toUpperCase(), maxWidth), x, y)
  ctx.letterSpacing = "0px"
}

function drawTitle(ctx, title, x, y, maxWidth, size) {
  ctx.fillStyle = PALETTE.ink
  ctx.font = font(800, size)
  ctx.letterSpacing = "-0.5px"
  ctx.fillText(ellipsize(ctx, title, maxWidth), x, y)
  ctx.letterSpacing = "0px"
}

// Two lines: [tag] / title / "19h · place".
function drawRoomyRow(ctx, row, { top, height, left, right, scale }) {
  const mid = top + height / 2
  const pillX = countPill(ctx, row, { mid, right, scale, size: 46, height: 70 })
  const textMax = pillX - left - 28
  const meta = [row.time, row.place].filter(Boolean).join(" · ")
  const tagH = row.tag ? 30 * scale : 0
  const titleH = 48 * scale
  const metaH = meta ? 40 * scale : 0
  let y = mid - (tagH + titleH + metaH) / 2

  if (row.tag) {
    drawTag(ctx, row.tag, left, y + 21 * scale, textMax, scale)
    y += tagH
  }
  drawTitle(ctx, row.title, left, y + 38 * scale, textMax, 42 * scale)
  y += titleH
  if (meta) {
    ctx.fillStyle = PALETTE.muted
    ctx.font = font(400, 29 * scale)
    ctx.fillText(ellipsize(ctx, meta, textMax), left, y + 32 * scale)
  }
}

// One line: time · [tag over] title · count. The place is left out.
function drawDenseRow(ctx, row, { top, height, left, right, scale }) {
  const mid = top + height / 2
  const pillX = countPill(ctx, row, { mid, right, scale, size: 38, height: 58 })
  const timeW = 140 * scale
  const titleMax = pillX - left - timeW - 24

  ctx.fillStyle = PALETTE.muted
  ctx.font = font(700, 32 * scale)
  ctx.textBaseline = "middle"
  ctx.fillText(row.time || "", left, mid + 1)
  ctx.textBaseline = "alphabetic"

  if (row.tag) {
    drawTag(ctx, row.tag, left + timeW, mid - 18 * scale, titleMax, scale)
    drawTitle(ctx, row.title, left + timeW, mid + 24 * scale, titleMax, 38 * scale)
  } else {
    drawTitle(ctx, row.title, left + timeW, mid + 13 * scale, titleMax, 38 * scale)
  }
}

const ROWS = {
  roomy: { height: 132, draw: drawRoomyRow, minScale: 0.85 },
  dense: { height: 92, draw: drawDenseRow, minScale: 0.78 },
}
const PILL_H = 50
const PILL_GAP = 14
const CARD_PAD = 8
const DAY_GAP = 30
const MORE_H = 60
const MAX_SCALE = 1.1

const dayHeight = (day, kind) => PILL_H + PILL_GAP + CARD_PAD * 2 + day.rows.length * ROWS[kind].height
const listHeight = (days, kind) => days.reduce((sum, day) => sum + dayHeight(day, kind), 0) + DAY_GAP * Math.max(0, days.length - 1)
const rowCount = days => days.reduce((sum, day) => sum + day.rows.length, 0)

// Two-line rows if everything fits, then one-line rows; failing both, keep
// whole days (never half a day) and close with "+N rolezinhos".
function plan(days, available) {
  for (const kind of ["roomy", "dense"]) {
    const scale = Math.min(MAX_SCALE, available / listHeight(days, kind))
    if (scale >= ROWS[kind].minScale) return { kind, scale, days, extra: 0 }
  }

  const scale = ROWS.dense.minScale
  const budget = available / scale - MORE_H
  const kept = []
  let used = 0
  for (const day of days) {
    const height = dayHeight(day, "dense") + (kept.length ? DAY_GAP : 0)
    if (used + height > budget) break
    kept.push(day)
    used += height
  }
  return { kind: "dense", scale, days: kept, extra: rowCount(days) - rowCount(kept) }
}

function choose(days) {
  for (const height of HEIGHTS) {
    const layout = plan(days, height - LIST_TOP - FOOTER_H)
    if (layout.extra === 0) return { height, layout }
  }
  const height = HEIGHTS[HEIGHTS.length - 1]
  return { height, layout: plan(days, height - LIST_TOP - FOOTER_H) }
}

function drawDayPill(ctx, label, x, y, scale) {
  ctx.font = font(800, 25 * scale)
  ctx.letterSpacing = "1px"
  const text = label.toUpperCase()
  const w = ctx.measureText(text).width + 40 * scale
  const h = PILL_H * scale
  ctx.fillStyle = PALETTE.ink
  pill(ctx, x, y, w, h)
  ctx.fillStyle = PALETTE.card
  ctx.textBaseline = "middle"
  ctx.fillText(text, x + 20 * scale, y + h / 2 + 1)
  ctx.textBaseline = "alphabetic"
  ctx.letterSpacing = "0px"
}

// Each day: a date pill on the background, then a card with that day's rows.
function drawDays(ctx, height, { kind, scale, days, extra }) {
  const cardX = PAD - 24
  const cardW = WIDTH - 2 * cardX
  const left = cardX + 44
  const right = cardX + cardW - 44
  const row = ROWS[kind]
  const available = height - LIST_TOP - FOOTER_H
  const used = (listHeight(days, kind) + (extra ? MORE_H : 0)) * scale
  let top = LIST_TOP + Math.max(0, (available - used) / 2)

  days.forEach(day => {
    drawDayPill(ctx, day.date || "Sem data", cardX + 8, top, scale)
    top += (PILL_H + PILL_GAP) * scale

    const cardH = (CARD_PAD * 2 + day.rows.length * row.height) * scale
    ctx.save()
    ctx.shadowColor = PALETTE.shadow
    ctx.shadowBlur = 36
    ctx.shadowOffsetY = 12
    ctx.fillStyle = PALETTE.card
    ctx.beginPath()
    ctx.roundRect(cardX, top, cardW, cardH, 36)
    ctx.fill()
    ctx.restore()

    let rowTop = top + CARD_PAD * scale
    day.rows.forEach((item, i) => {
      if (i > 0) {
        ctx.fillStyle = PALETTE.hairline
        ctx.fillRect(left, rowTop, right - left, 2)
      }
      row.draw(ctx, item, { top: rowTop, height: row.height * scale, left, right, scale })
      rowTop += row.height * scale
    })
    top += cardH + DAY_GAP * scale
  })

  if (extra > 0) {
    ctx.fillStyle = PALETTE.muted
    ctx.font = font(700, 32 * scale)
    ctx.fillText(`+${extra} ${extra === 1 ? "rolezinho" : "rolezinhos"}`, cardX + 8, top + 20 * scale)
  }
}

export function drawFooter(ctx, host, height) {
  const size = 28
  const before = "Feito com "
  const after = " em "
  const heartW = 30

  ctx.font = font(600, size)
  const beforeW = ctx.measureText(before).width
  const afterW = ctx.measureText(after).width
  ctx.font = font(700, size)
  const hostW = ctx.measureText(host).width

  let x = (WIDTH - (beforeW + heartW + afterW + hostW)) / 2
  const y = height - 60

  ctx.fillStyle = PALETTE.muted
  ctx.font = font(600, size)
  ctx.fillText(before, x, y)
  x += beforeW

  ctx.save()
  ctx.translate(x + 2, y - 24)
  ctx.scale(size / 24, size / 24)
  ctx.fillStyle = PALETTE.accent
  ctx.fill(new Path2D(HEART))
  ctx.restore()
  x += heartW

  ctx.fillStyle = PALETTE.muted
  ctx.fillText(after, x, y)
  x += afterW

  ctx.fillStyle = PALETTE.ink
  ctx.font = font(700, size)
  ctx.fillText(host, x, y)
}

export async function drawShareImage(canvas, days, host) {
  const [logo] = await Promise.all([loadLogo(), loadFonts()])
  const { height, layout } = choose(days)
  canvas.width = WIDTH
  canvas.height = height
  const ctx = canvas.getContext("2d")

  paintBackground(ctx, height)

  drawHeader(ctx, host, logo)
  drawDays(ctx, height, layout)
  drawFooter(ctx, host, height)
}

export function paintBackground(ctx, height) {
  ctx.fillStyle = PALETTE.bg
  ctx.fillRect(0, 0, WIDTH, height)
  const glow = ctx.createRadialGradient(WIDTH - 60, 40, 0, WIDTH - 60, 40, 520)
  glow.addColorStop(0, PALETTE.glow)
  glow.addColorStop(1, PALETTE.glowEnd)
  ctx.fillStyle = glow
  ctx.fillRect(0, 0, WIDTH, height)
}

// Each kind reads its own JSON from `data-image` and names its file.
const KINDS = {
  multi: {
    filename: "rolezinhos.png",
    draw: (canvas, data, host) => drawShareImage(canvas, data, host),
  },
  event: {
    filename: data => `${data.slug || "rolezinho"}.png`,
    draw: (canvas, data, host) => drawEventShareImage(canvas, data, host),
  },
}

function toFile(canvas, filename) {
  return new Promise((resolve, reject) =>
    canvas.toBlob(blob => blob ? resolve(new File([blob], filename, { type: "image/png" })) : reject(), "image/png"))
}

// The link is attached inside `container` (the hook element, within the
// sheet): a click on an element outside the bottom sheet counts as a
// click-away and closes it.
function download(file, container) {
  const url = URL.createObjectURL(file)
  const link = document.createElement("a")
  link.href = url
  link.download = file.name
  link.hidden = true
  container.appendChild(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

export const ShareImage = {
  mounted() {
    this.canvas = this.el.querySelector("canvas")
    this.onClick = event => {
      const button = event.target.closest("[data-share-image-action]")
      if (button && button.dataset.target === this.el.id) this.act(button.dataset.shareImageAction)
    }
    document.addEventListener("click", this.onClick)
    this.render()
  },

  updated() {
    this.render()
  },

  destroyed() {
    document.removeEventListener("click", this.onClick)
  },

  render() {
    const kind = KINDS[this.el.dataset.kind || "multi"]
    const data = JSON.parse(this.el.dataset.image || "null")
    this.filename = typeof kind.filename === "function" ? kind.filename(data) : kind.filename
    this.drawing = kind.draw(this.canvas, data, this.el.dataset.host || "")
  },

  async act(action) {
    await this.drawing
    const file = await toFile(this.canvas, this.filename)
    if (action === "share" && navigator.canShare?.({ files: [file] })) {
      try { await navigator.share({ files: [file] }) } catch (_) { }
    } else {
      download(file, this.el)
    }
  },
}
