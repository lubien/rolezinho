defmodule RolezinhoWeb.Markdown.DocScrubber do
  @moduledoc """
  The allowlist for the developer docs rendered by
  `RolezinhoWeb.Markdown.render_trusted_doc/1`.

  The docs are files in the repository, not user input, so this exists as
  defense in depth: whatever the renderer emits, only the tags a doc
  actually needs reach the page. Compared with
  `RolezinhoWeb.Markdown.Scrubber` it adds tables, heading ids (for anchor
  links), the heading anchor's own attributes, and same-site links
  (`/path`, `#fragment`). Still no images, no styles, no scripts, no event
  attributes.
  """

  use HtmlSanitizeEx, extend: :strip_tags

  allow_tag_with_uri_attributes("a", ["href"], ["http", "https", "mailto"])
  allow_tag_with_these_attributes("a", ["id", "aria-label", "data-heading-content"])
  allow_tag_with_this_attribute_values("a", "class", ["anchor"])
  allow_tag_with_this_attribute_values("a", "target", ["_blank"])
  allow_tag_with_this_attribute_values("a", "rel", ["noopener noreferrer"])

  allow_tag_with_these_attributes("p", [])
  allow_tag_with_these_attributes("br", [])
  allow_tag_with_these_attributes("strong", [])
  allow_tag_with_these_attributes("em", [])
  allow_tag_with_these_attributes("del", [])
  allow_tag_with_these_attributes("code", [])
  allow_tag_with_these_attributes("pre", [])
  allow_tag_with_these_attributes("blockquote", [])
  allow_tag_with_these_attributes("ul", [])
  allow_tag_with_these_attributes("ol", [])
  allow_tag_with_these_attributes("li", [])
  allow_tag_with_these_attributes("hr", [])
  allow_tag_with_these_attributes("h1", ["id"])
  allow_tag_with_these_attributes("h2", ["id"])
  allow_tag_with_these_attributes("h3", ["id"])
  allow_tag_with_these_attributes("h4", ["id"])
  allow_tag_with_these_attributes("h5", ["id"])
  allow_tag_with_these_attributes("h6", ["id"])
  allow_tag_with_these_attributes("table", [])
  allow_tag_with_these_attributes("thead", [])
  allow_tag_with_these_attributes("tbody", [])
  allow_tag_with_these_attributes("tr", [])
  allow_tag_with_these_attributes("th", [])
  allow_tag_with_these_attributes("td", [])
  allow_tag_with_this_attribute_values("th", "align", ["left", "center", "right"])
  allow_tag_with_this_attribute_values("td", "align", ["left", "center", "right"])
end
