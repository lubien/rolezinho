defmodule RolezinhoWeb.Markdown do
  @moduledoc """
  The only module that calls MDEx (`SECURITY.md`, section 1). It has two
  entry points, and they must not be mixed up:

    * `render/1` — the one path for organizer-written text. Everything
      below describes it.
    * `render_trusted_doc/2` — the developer docs in `priv/static/docs/`.
      Files shipped with the release, rendered at compile time by
      `RolezinhoWeb.Docs`; never call it on anything a user wrote. It
      keeps `escape: true` and has its own allowlist
      (`RolezinhoWeb.Markdown.DocScrubber`), but allows what docs need and
      organizer text must not have: tables, heading anchors, same-site
      links.

  The pipeline, in order:

    1. WhatsApp markup becomes markdown (`Rolezinho.Event.WhatsMarkup`).
    2. MDEx parses it with `escape: true`: any raw HTML the organizer typed —
       inline or at the start of a line — is rendered as escaped text, and
       link URLs and titles are attribute-escaped.
    3. A link whose scheme isn't `http`, `https`, or `mailto` (`javascript:`,
       `data:`, …) is reduced to its text. Every remaining link gets
       `target="_blank"` and `rel="noopener noreferrer nofollow"`.
    4. The result goes through an allowlist sanitizer
       (`RolezinhoWeb.Markdown.Scrubber`), so no tag or attribute outside the
       allowlist reaches the page even if a rendering option changes.

  Bare URLs (`https://…`) become links on their own (GFM autolink).
  """

  alias Rolezinho.Event.WhatsMarkup
  alias RolezinhoWeb.Markdown.DocScrubber
  alias RolezinhoWeb.Markdown.Scrubber

  @doc """
  Renders organizer text to sanitized HTML, ready for `raw/1`.

  ## Examples

      iex> RolezinhoWeb.Markdown.render("Veja https://example.com")
      "<p>Veja <a target=\\"_blank\\" rel=\\"noopener noreferrer nofollow\\" href=\\"https://example.com\\">https://example.com</a></p>"
  """
  @spec render(String.t()) :: String.t()
  def render(text) when is_binary(text) do
    text
    |> WhatsMarkup.to_markdown()
    |> MDEx.parse_document!(options())
    |> MDEx.traverse_and_update(&unwrap_unsafe_links/1)
    |> MDEx.to_html!(options())
    |> open_links_safely()
    |> Scrubber.sanitize()
  end

  defp options do
    [
      extension: [strikethrough: true, autolink: true],
      render: [hardbreaks: true, escape: true, unsafe: false]
    ]
  end

  # A link node can't be replaced by its children from its own callback, so the
  # unwrapping happens one level up, on whichever node holds the link.
  defp unwrap_unsafe_links(%{nodes: children} = node) when is_list(children) do
    %{node | nodes: Enum.flat_map(children, &keep_or_unwrap/1)}
  end

  defp unwrap_unsafe_links(node), do: node

  defp keep_or_unwrap(%MDEx.Link{url: url, nodes: children} = link) do
    if safe_scheme?(url), do: [link], else: children
  end

  defp keep_or_unwrap(node), do: [node]

  defp safe_scheme?(url), do: Regex.match?(~r/\A\s*(https?|mailto):/i, url)

  @doc """
  Renders one of the repository's developer docs to sanitized HTML.

  Only for files under `priv/static/docs/`, at compile time (see
  `RolezinhoWeb.Docs`). Never pass user input: the allowlist here is wider
  than `render/1`'s.

  `doc_links` maps a doc's markdown path to its HTML page (for example
  `%{"/api.md" => "/docs/api"}`). Links to those paths, and code spans that
  are exactly one of them, become links to the HTML page, so a human
  reading the HTML version stays in the HTML version.

  Links survive only when they are same-site (`/path`, `#fragment`) or
  `http`, `https`, `mailto`; outside links open in a new tab.
  """
  @spec render_trusted_doc(String.t(), %{String.t() => String.t()}) :: String.t()
  def render_trusted_doc(markdown, doc_links \\ %{})
      when is_binary(markdown) and is_map(doc_links) do
    markdown
    |> MDEx.parse_document!(doc_options())
    |> MDEx.traverse_and_update(&link_doc_nodes(&1, doc_links))
    |> MDEx.to_html!(doc_options())
    |> open_outside_links()
    |> HtmlSanitizeEx.Scrubber.scrub(DocScrubber)
  end

  defp doc_options do
    [
      extension: [table: true, strikethrough: true, autolink: true, header_id_prefix: ""],
      render: [escape: true, unsafe: false]
    ]
  end

  defp link_doc_nodes(%MDEx.Link{} = link, _doc_links), do: link

  defp link_doc_nodes(%{nodes: children} = node, doc_links) when is_list(children) do
    %{node | nodes: Enum.flat_map(children, &doc_child(&1, doc_links))}
  end

  defp link_doc_nodes(node, _doc_links), do: node

  defp doc_child(%MDEx.Link{url: url, nodes: children} = link, doc_links) do
    cond do
      Map.has_key?(doc_links, url) -> [%{link | url: Map.fetch!(doc_links, url)}]
      doc_link_allowed?(url) -> [link]
      true -> children
    end
  end

  defp doc_child(%MDEx.Code{literal: literal} = code, doc_links) do
    case Map.fetch(doc_links, literal) do
      {:ok, page} -> [%MDEx.Link{url: page, title: "", nodes: [code]}]
      :error -> [code]
    end
  end

  defp doc_child(node, _doc_links), do: [node]

  # Same-site paths and fragments, or a safe scheme. A protocol-relative
  # `//host` is an outside link in disguise, so it doesn't count as same-site.
  defp doc_link_allowed?("#" <> _fragment), do: true
  defp doc_link_allowed?("//" <> _host), do: false
  defp doc_link_allowed?("/" <> _path), do: true
  defp doc_link_allowed?(url), do: safe_scheme?(url)

  defp open_outside_links(html) do
    String.replace(
      html,
      ~s(<a href="http),
      ~s(<a target="_blank" rel="noopener noreferrer" href="http)
    )
  end

  # With `escape: true` every `<` the organizer typed is already `&lt;`, so the
  # only literal `<a ` in the output is a link MDEx rendered itself.
  defp open_links_safely(html) do
    String.replace(html, "<a ", ~s(<a target="_blank" rel="noopener noreferrer nofollow" ))
  end
end
