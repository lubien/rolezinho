// Draws the "lineup" share image of a single event: facts up top, then a
// board of numbered tiles (3 per row) for the main list and the reserves.
//
// The data comes from `Rolezinho.EventShare.to_image/1`, which already caps
// the boards (24 + 6) and builds the closing "E mais ..." line. Like the
// multi-share image, it is always drawn in the light theme.
import { PALETTE, WIDTH, PAD, loadFonts, font, ellipsize, paintBackground } from "./share_canvas"

// 4:5 (feed post) when the board fits; 9:16 (story) when it doesn't.
const HEIGHTS = [1350, 1920]
const INNER = WIDTH - 2 * PAD
const COLS = 3
const GAP = 16
const TILE_W = (INNER - GAP * (COLS - 1)) / COLS
const TILE_H = 84
const FACT_H = 118
const SECTION_H = 56
const SECTION_GAP = 36
const MORE_H = 64
const FOOTER_H = 120
const TAG_H = 40
const TITLE_H = 104

const tilesHeight = count => {
  const rows = Math.ceil(count / COLS)
  return rows ? rows * TILE_H + (rows - 1) * GAP : 0
}

function facts(data) {
  return [
    data.when && { label: "Quando", value: data.when },
    data.place && { label: "Onde", value: data.place },
    data.price && { label: "Valor", value: data.price },
    { label: "Vagas", value: data.spots, highlight: data.full },
  ].filter(Boolean)
}

function contentHeight(data) {
  const factRows = Math.ceil(facts(data).length / 2)
  let h = (data.tag ? TAG_H : 0) + TITLE_H + SECTION_GAP
  h += factRows * FACT_H + (factRows - 1) * GAP
  h += SECTION_GAP + SECTION_H + tilesHeight(data.main.length)
  if (data.wait.length) h += SECTION_GAP + SECTION_H + tilesHeight(data.wait.length)
  if (data.more) h += MORE_H
  return h
}

function drawTitle(ctx, title, y) {
  ctx.fillStyle = PALETTE.ink
  ctx.letterSpacing = "-3px"
  let size = 96
  ctx.font = font(900, size)
  while (size > 60 && ctx.measureText(title).width > INNER) {
    size -= 4
    ctx.font = font(900, size)
  }
  ctx.fillText(ellipsize(ctx, title, INNER), PAD, y + 80)
  ctx.letterSpacing = "0px"
}

function drawLabel(ctx, text, x, y, maxWidth, color = PALETTE.accentInk) {
  ctx.fillStyle = color
  ctx.font = font(800, 22)
  ctx.letterSpacing = "2px"
  ctx.fillText(ellipsize(ctx, text.toUpperCase(), maxWidth), x, y)
  ctx.letterSpacing = "0px"
}

function card(ctx, x, y, w, h, radius, fill) {
  ctx.save()
  ctx.shadowColor = PALETTE.shadow
  ctx.shadowBlur = 24
  ctx.shadowOffsetY = 8
  ctx.fillStyle = fill
  ctx.beginPath()
  ctx.roundRect(x, y, w, h, radius)
  ctx.fill()
  ctx.restore()
}

function drawFacts(ctx, items, top) {
  const w = (INNER - GAP) / 2
  items.forEach((item, i) => {
    const x = PAD + (i % 2) * (w + GAP)
    const y = top + Math.floor(i / 2) * (FACT_H + GAP)
    card(ctx, x, y, w, FACT_H, 24, PALETTE.card)
    drawLabel(ctx, item.label, x + 28, y + 44, w - 56, PALETTE.muted)
    ctx.fillStyle = item.highlight ? PALETTE.accentInk : PALETTE.ink
    ctx.font = font(800, 34)
    ctx.fillText(ellipsize(ctx, item.value, w - 56), x + 28, y + 90)
  })
  const rows = Math.ceil(items.length / 2)
  return top + rows * FACT_H + (rows - 1) * GAP
}

function drawCheck(ctx, cx, cy) {
  ctx.fillStyle = PALETTE.accent
  ctx.beginPath()
  ctx.arc(cx, cy, 17, 0, Math.PI * 2)
  ctx.fill()
  ctx.strokeStyle = PALETTE.accentContent
  ctx.lineWidth = 4
  ctx.lineCap = "round"
  ctx.lineJoin = "round"
  ctx.beginPath()
  ctx.moveTo(cx - 8, cy + 1)
  ctx.lineTo(cx - 2, cy + 7)
  ctx.lineTo(cx + 9, cy - 6)
  ctx.stroke()
}

// A filled tile: number, name, and a check when paid. An open slot (name
// null) is a dashed outline carrying only its number.
function drawTile(ctx, slot, number, x, y, reserve) {
  const open = slot.name === null
  if (open) {
    ctx.save()
    ctx.strokeStyle = PALETTE.hairline
    ctx.lineWidth = 3
    ctx.setLineDash([10, 8])
    ctx.beginPath()
    ctx.roundRect(x + 1.5, y + 1.5, TILE_W - 3, TILE_H - 3, 18)
    ctx.stroke()
    ctx.restore()
  } else {
    card(ctx, x, y, TILE_W, TILE_H, 18, reserve ? PALETTE.tint : PALETTE.card)
  }

  const mid = y + TILE_H / 2
  ctx.textBaseline = "middle"
  ctx.font = font(900, 26)
  ctx.fillStyle = open ? PALETTE.hairline : PALETTE.accentInk
  ctx.fillText(number, x + 20, mid + 1)
  const numberW = ctx.measureText(reserve ? "R6" : "00").width + 14

  if (!open) {
    const checkW = slot.paid ? 44 : 0
    ctx.font = font(700, 28)
    ctx.fillStyle = PALETTE.ink
    ctx.fillText(ellipsize(ctx, slot.name, TILE_W - 40 - numberW - checkW), x + 20 + numberW, mid + 1)
    if (slot.paid) drawCheck(ctx, x + TILE_W - 34, mid)
  }
  ctx.textBaseline = "alphabetic"
}

function drawBoard(ctx, slots, top, reserve) {
  slots.forEach((slot, i) => {
    const x = PAD + (i % COLS) * (TILE_W + GAP)
    const y = top + Math.floor(i / COLS) * (TILE_H + GAP)
    const number = reserve ? `R${i + 1}` : String(i + 1).padStart(2, "0")
    drawTile(ctx, slot, number, x, y, reserve)
  })
  return top + tilesHeight(slots.length)
}

function drawLink(ctx, host, slug, height) {
  const before = `${host}/r/`
  ctx.font = font(600, 28)
  const beforeW = ctx.measureText(before).width
  ctx.font = font(800, 28)
  const slugW = ctx.measureText(slug).width
  const x = (WIDTH - beforeW - slugW) / 2
  const y = height - 60

  ctx.fillStyle = PALETTE.muted
  ctx.font = font(600, 28)
  ctx.fillText(before, x, y)
  ctx.fillStyle = PALETTE.ink
  ctx.font = font(800, 28)
  ctx.fillText(slug, x + beforeW, y)
}

export async function drawEventShareImage(canvas, data, host) {
  await loadFonts()
  const needed = PAD + contentHeight(data) + FOOTER_H
  const height = HEIGHTS.find(h => h >= needed) || HEIGHTS[HEIGHTS.length - 1]
  canvas.width = WIDTH
  canvas.height = height
  const ctx = canvas.getContext("2d")
  paintBackground(ctx, height)

  let top = PAD + Math.max(0, (height - needed) / 2)

  if (data.tag) {
    drawLabel(ctx, data.tag, PAD, top + 26, INNER)
    top += TAG_H
  }
  drawTitle(ctx, data.title, top)
  top += TITLE_H + SECTION_GAP

  top = drawFacts(ctx, facts(data), top) + SECTION_GAP

  drawLabel(ctx, "Confirmados", PAD, top + 34, INNER, PALETTE.ink)
  top = drawBoard(ctx, data.main, top + SECTION_H, false)

  if (data.wait.length) {
    top += SECTION_GAP
    drawLabel(ctx, data.wait_label, PAD, top + 34, INNER, PALETTE.ink)
    top = drawBoard(ctx, data.wait, top + SECTION_H, true)
  }

  if (data.more) {
    ctx.fillStyle = PALETTE.muted
    ctx.font = font(700, 30)
    ctx.textAlign = "center"
    ctx.fillText(data.more, WIDTH / 2, top + 50)
    ctx.textAlign = "left"
  }

  drawLink(ctx, host, data.slug, height)
}
