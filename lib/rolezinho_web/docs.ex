defmodule RolezinhoWeb.Docs do
  @moduledoc """
  The developer docs, in two versions built from one source.

  Each page is a markdown file in `priv/static/docs/`. That file is the
  only source: it is served as-is for LLMs and scripts (`/api.md`,
  `/webhooks.md`, ...) and rendered into the HTML page humans read
  (`/docs/api`, `/docs/webhooks`, ...). Both are built from the same
  embedded file at compile time, so the two versions can't drift apart;
  editing a doc means editing its `.md`, and both URLs change together.

  Rendering goes through `RolezinhoWeb.Markdown.render_trusted_doc/2`,
  which is meant only for these repository files, never for user input.

  The `https://<host>` placeholder in every doc is replaced with the
  endpoint's public URL at request time, in both versions.
  """

  alias RolezinhoWeb.Endpoint
  alias RolezinhoWeb.Markdown

  @type page :: %{
          slug: String.t(),
          title: String.t(),
          summary: String.t(),
          markdown_path: String.t(),
          html_path: String.t()
        }

  @pages [
    %{
      slug: "agents",
      file: "agents.md",
      title: "Visão geral",
      summary: "As formas de integrar com o Rolezinho e quando usar cada uma."
    },
    %{
      slug: "api",
      file: "api.md",
      title: "API REST",
      summary: "Ler e mudar seus rolês, grupos e listas com uma chave de API."
    },
    %{
      slug: "webhooks",
      file: "webhooks.md",
      title: "Webhooks",
      summary: "Receber um aviso assinado quando um rolê seu muda."
    },
    %{
      slug: "atualizar",
      file: "atualizar.md",
      title: "Atualizar pelo chat",
      summary: "Links que um assistente monta para alguém atualizar a lista sem API."
    }
  ]

  for %{file: file} <- @pages do
    @external_resource Application.app_dir(:rolezinho, Path.join("priv/static/docs", file))
  end

  @doc_links Map.new(@pages, &{"/" <> &1.file, "/docs/" <> &1.slug})

  @rendered Map.new(@pages, fn %{slug: slug, file: file} ->
              markdown =
                :rolezinho
                |> Application.app_dir(Path.join("priv/static/docs", file))
                |> File.read!()

              {slug,
               %{markdown: markdown, html: Markdown.render_trusted_doc(markdown, @doc_links)}}
            end)

  @doc "Every doc page, in display order."
  @spec pages() :: [page()]
  def pages do
    Enum.map(@pages, fn page ->
      page
      |> Map.take([:slug, :title, :summary])
      |> Map.merge(%{markdown_path: "/" <> page.file, html_path: "/docs/" <> page.slug})
    end)
  end

  @doc "The page with `slug`, or `nil`."
  @spec get_page(String.t()) :: page() | nil
  def get_page(slug) when is_binary(slug), do: Enum.find(pages(), &(&1.slug == slug))

  @doc "The markdown version of a page, with the host filled in."
  @spec markdown(String.t()) :: String.t()
  def markdown(slug) do
    %{markdown: markdown} = Map.fetch!(@rendered, slug)
    String.replace(markdown, "https://<host>", Endpoint.url())
  end

  @doc """
  The HTML version of a page, with the host filled in. Safe for `raw/1`:
  rendered from a repository file by `Markdown.render_trusted_doc/2`.
  """
  @spec html(String.t()) :: String.t()
  def html(slug) do
    %{html: html} = Map.fetch!(@rendered, slug)

    html
    |> String.replace("https://&lt;host&gt;", Endpoint.url())
    |> String.replace("https://<host>", Endpoint.url())
  end
end
