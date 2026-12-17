defmodule RolezinhoWeb.ImagePalette do
  @moduledoc """
  The light-theme colors of the server-drawn images (`RolezinhoWeb.OgImage`
  and `RolezinhoWeb.EventShareImage`), as hex: resvg does not parse `oklch`.

  Paired source: the light-theme `colors` frontmatter in `DESIGN.md`.
  """

  def ink, do: "#15130f"
  def canvas, do: "#ede7de"
  def surface, do: "#fbf6f1"
  def tint, do: "#fdecdd"
  def accent, do: "#f2751f"
  def accent_ink, do: "#c85d15"
  def accent_content, do: "#ffffff"
  def hairline, do: "#cfc6ba"
  def muted, do: "#696763"
  def secondary, do: "#59554e"
end
