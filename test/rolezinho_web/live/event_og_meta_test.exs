defmodule RolezinhoWeb.EventOgMetaTest do
  use RolezinhoWeb.ConnCase, async: false

  alias Rolezinho.Events

  defp meta_content(html, selector) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute("content")
  end

  test "the event page carries Open Graph tags pointing at the preview image", %{conn: conn} do
    {:ok, event} =
      Events.create(%{
        "title" => "Vôlei",
        "slug" => "volei",
        "main_size" => "3",
        "wait_size" => "0"
      })

    {:ok, _} = Events.add_to_main(event, "Alice")

    html = conn |> get("/r/volei") |> html_response(200)

    assert [image] = meta_content(html, ~s(meta[property="og:image"]))
    assert image =~ ~r{/r/volei/og\.png\?v=\d+-\d+$}
    assert meta_content(html, ~s(meta[property="og:title"])) == ["Vôlei"]
    assert [description] = meta_content(html, ~s(meta[property="og:description"]))
    assert description =~ "1/3 confirmado"
    refute description =~ "Alice"
    assert meta_content(html, ~s(meta[name="twitter:card"])) == ["summary_large_image"]
  end

  test "pages without a preview card carry no Open Graph tags", %{conn: conn} do
    html = conn |> get("/") |> html_response(200)

    assert meta_content(html, ~s(meta[property="og:image"])) == []
  end
end
