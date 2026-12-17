defmodule RolezinhoWeb.ChangelogLiveTest do
  use RolezinhoWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Rolezinho.Changelog

  test "the home footer links to the repo, the author and the changelog", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, ~s{#footer-repo[href="https://github.com/lubien/rolezinho"]})
    assert has_element?(view, ~s{#footer-author[href="https://lubien.dev"]})
    assert has_element?(view, ~s{#footer-changelog[href="/novidades"]})
    assert has_element?(view, ~s{#footer-developers[href="/docs"]})
  end

  test "lists every changelog entry with a link to its pull request", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/novidades")

    for entry <- Changelog.entries() do
      assert has_element?(view, "#changelog-pr-#{entry.pr}")

      assert has_element?(
               view,
               ~s{#changelog-pr-#{entry.pr} a[href="#{Changelog.pr_url(entry.pr)}"]}
             )
    end

    assert has_element?(view, "#changelog-2026-12-07")
  end

  test "groups entries by date, newest first" do
    dates = Enum.map(Changelog.by_date(), fn {date, _} -> date end)

    assert dates == Enum.sort(dates, {:desc, Date})
  end
end
