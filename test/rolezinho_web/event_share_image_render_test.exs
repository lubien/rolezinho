defmodule RolezinhoWeb.EventShareImageRenderTest do
  use ExUnit.Case, async: true

  alias RolezinhoWeb.EventShareImage

  defp image(attrs) do
    Map.merge(
      %{
        slug: "volei",
        title: "Vôlei de quinta",
        tag: nil,
        when: "Qui 10/12 · 19h",
        place: nil,
        price: nil,
        spots: "1/3",
        full: false,
        main: [%{name: "Ana", paid: true}, %{name: nil, paid: false}, %{name: nil, paid: false}],
        wait_label: "Reservas",
        wait: [],
        more: nil
      },
      attrs
    )
  end

  describe "to_svg/1" do
    test "uses the feed height when the board fits and the story height when it doesn't" do
      assert EventShareImage.to_svg(image(%{})) =~ ~s|height="1350"|

      crowded = List.duplicate(%{name: "Pessoa", paid: false}, 24)
      reserves = List.duplicate(%{name: "Reserva", paid: false}, 6)

      assert EventShareImage.to_svg(image(%{main: crowded, wait: reserves, more: "E mais 3"})) =~
               ~s|height="1920"|
    end

    test "escapes user-written text" do
      svg =
        EventShareImage.to_svg(image(%{title: "<b>&</b>", main: [%{name: "<x>", paid: false}]}))

      refute svg =~ "<b>"
      refute svg =~ "<x>"
      assert svg =~ "&lt;b&gt;&amp;&lt;/b&gt;"
    end

    test "ellipsizes a name too long for its tile" do
      long = String.duplicate("Maximiliano ", 4)
      svg = EventShareImage.to_svg(image(%{main: [%{name: long, paid: false}]}))

      refute svg =~ long
      assert svg =~ "…"
    end
  end

  describe "render_jpeg/1" do
    test "returns JPEG bytes" do
      assert {:ok, <<0xFF, 0xD8, 0xFF, _rest::binary>>} = EventShareImage.render_jpeg(image(%{}))
    end
  end
end
