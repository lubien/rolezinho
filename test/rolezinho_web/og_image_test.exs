defmodule RolezinhoWeb.OgImageTest do
  use Rolezinho.DataCase, async: true

  alias Rolezinho.Event
  alias Rolezinho.Event.Attendee
  alias Rolezinho.Group
  alias RolezinhoWeb.OgImage

  defp event(overrides \\ %{}) do
    struct!(
      %Event{
        slug: "volei",
        title: "Vôlei",
        header: "Local: Rua Secreta 42\nData: 14/12/2026\nHorário: 19:00 (BRT)",
        main_capacity: 4,
        main_list: [%Attendee{name: "Alice"}, %Attendee{name: "Bruno"}],
        wait_enabled: true,
        wait_list: [%Attendee{name: "Carla"}],
        split_method: :per_person,
        price_cents: 2500,
        updated_at: ~U[2026-12-07 10:00:00Z]
      },
      overrides
    )
  end

  describe "build_card/2" do
    test "carries counts, date, status and price for an open event" do
      card = OgImage.build_card(event(), nil)

      assert %{filled: 2, capacity: 4, waiting: 1, status: :open, protected?: false} = card
      assert card.price == "R$ 25 por pessoa"
      assert card.when =~ "14 de dezembro de 2026"
    end

    test "drops the price of a password-protected event" do
      card = OgImage.build_card(event(%{password: "segredo"}), nil)

      assert card.protected?
      assert card.price == nil
    end

    test "is generic for an event inside a password-protected group" do
      group = %Group{password: "grupo"}
      assert OgImage.build_card(event(), group) == :generic
    end

    test "is not generic for an event inside an open group" do
      assert %{title: "Vôlei"} = OgImage.build_card(event(), %Group{password: nil})
    end

    test "is generic for a missing event" do
      assert OgImage.build_card(nil, nil) == :generic
    end

    test "reports a full list" do
      assert %{status: :full} = OgImage.build_card(event(%{main_capacity: 2}), nil)
    end
  end

  describe "to_svg/1" do
    test "never includes names, location, or the password" do
      svg = event(%{password: "segredo"}) |> OgImage.build_card(nil) |> OgImage.to_svg()

      for secret <- ["Alice", "Bruno", "Carla", "Rua Secreta", "segredo", "R$ 25"] do
        refute svg =~ secret
      end
    end

    test "escapes the title" do
      svg = event(%{title: ~s(<script>&"x")}) |> OgImage.build_card(nil) |> OgImage.to_svg()

      refute svg =~ "<script>"
      assert svg =~ "&lt;script&gt;&amp;"
    end
  end

  test "url/1 carries the manual version and updated_at" do
    assert OgImage.url(event()) =~ ~r{/r/volei/og\.png\?v=\d+-1796637600$}
  end

  test "description/1 summarizes counts and date" do
    assert OgImage.description(event()) ==
             "2/4 confirmados · 1 na reserva · Segunda, 14 de dezembro de 2026 · 19:00 (BRT)"
  end

  test "render_png/1 returns a PNG" do
    assert {:ok, <<0x89, "PNG", _rest::binary>>} =
             event() |> OgImage.build_card(nil) |> OgImage.render_png()
  end
end
