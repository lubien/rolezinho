defmodule RolezinhoWeb.DocsTest do
  @moduledoc """
  The developer docs ship in two versions — markdown for LLMs at `/<page>.md`
  and HTML for humans at `/docs/<page>` — built from one file each. These
  tests hold the pairing: every doc file is registered, every page answers
  on both URLs, and both URLs carry the same content.
  """
  use RolezinhoWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias RolezinhoWeb.Docs

  test "every markdown file in priv/static/docs is a registered page" do
    files =
      :rolezinho
      |> Application.app_dir("priv/static/docs")
      |> File.ls!()
      |> Enum.filter(&String.ends_with?(&1, ".md"))
      |> Enum.map(&("/" <> &1))
      |> Enum.sort()

    assert files == Docs.pages() |> Enum.map(& &1.markdown_path) |> Enum.sort()
  end

  for %{slug: slug} <- RolezinhoWeb.Docs.pages() do
    describe "#{slug}" do
      test "the markdown URL serves the registered source", %{conn: conn} do
        page = Docs.get_page(unquote(slug))
        conn = get(conn, page.markdown_path)

        assert response(conn, 200) == Docs.markdown(page.slug)
        assert ["text/markdown; charset=utf-8"] = get_resp_header(conn, "content-type")
      end

      test "the HTML page has every section of the markdown, and links back to it",
           %{conn: conn} do
        page = Docs.get_page(unquote(slug))
        {:ok, view, _html} = live(conn, page.html_path)

        assert has_element?(view, ~s{#docs-markdown-link[href="#{page.markdown_path}"]})

        for heading <- headings(Docs.markdown(page.slug)) do
          assert has_element?(view, "#docs-article h2", heading) or
                   has_element?(view, "#docs-article h3", heading),
                 "missing section #{inspect(heading)} in #{page.html_path}"
        end
      end

      test "both versions have the host filled in", %{conn: conn} do
        page = Docs.get_page(unquote(slug))
        refute Docs.markdown(page.slug) =~ "<host>"
        refute Docs.html(page.slug) =~ "&lt;host&gt;"

        {:ok, _view, html} = live(conn, page.html_path)
        refute html =~ "&lt;host&gt;"
      end
    end
  end

  # `## Title` and `### Title` lines, with inline code markers dropped so
  # they compare with the rendered heading's text.
  defp headings(markdown) do
    ~r/^\#{2,3} (.+)$/m
    |> Regex.scan(markdown, capture: :all_but_first)
    |> Enum.map(fn [heading] -> String.replace(heading, "`", "") end)
  end

  describe "/docs" do
    test "lists every page, linked to its HTML version", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/docs")

      for page <- Docs.pages() do
        assert has_element?(view, ~s{#docs-page-#{page.slug} a[href="#{page.html_path}"]})
      end
    end

    test "is linked from the home footer", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      assert has_element?(view, ~s{#footer-developers[href="/docs"]})
    end

    test "an unknown page goes back to the index", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/docs"}}} = live(conn, ~p"/docs/nope")
    end

    test "cross-references to another doc open its HTML page", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/docs/agents")
      assert has_element?(view, ~s{#docs-article a[href="/docs/webhooks"]})
      assert has_element?(view, ~s{#docs-article a[href="/docs/api"]})
    end
  end
end
