// Drawing primitives shared by the share images (`share_image.js` and
// `event_share_image.js`). Kept apart from both so neither imports the
// other: a cycle leaves these constants undefined at module load.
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
export const PAD = 80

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

export function paintBackground(ctx, height) {
  ctx.fillStyle = PALETTE.bg
  ctx.fillRect(0, 0, WIDTH, height)
  const glow = ctx.createRadialGradient(WIDTH - 60, 40, 0, WIDTH - 60, 40, 520)
  glow.addColorStop(0, PALETTE.glow)
  glow.addColorStop(1, PALETTE.glowEnd)
  ctx.fillStyle = glow
  ctx.fillRect(0, 0, WIDTH, height)
}
