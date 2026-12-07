defmodule Rolezinho.EventShareTest do
  use ExUnit.Case, async: true

  alias Rolezinho.Event
  alias Rolezinho.Event.Attendee
  alias Rolezinho.EventShare

  defp event(attrs) do
    struct!(
      %Event{
        slug: "volei",
        title: " Vôlei de quinta ",
        status: :active,
        main_capacity: 4,
        main_list: [],
        wait_list: [],
        wait_enabled: true,
        wait_intro: "Lista de reserva",
        split_method: :per_person
      },
      attrs
    )
  end

  defp people(count, prefix \\ "P"),
    do: Enum.map(1..count//1, &%Attendee{name: "#{prefix}#{&1}"})

  describe "to_image/1" do
    test "carries the facts and pads the board with open slots up to capacity" do
      image =
        EventShare.to_image(
          event(
            category: "Vôlei",
            local: "Arena Pituba",
            starts_at: ~U[2026-12-10 22:00:00Z],
            ends_at: ~U[2026-12-11 01:30:00Z],
            price_cents: 2500,
            main_list: [
              %Attendee{name: "Ana Beatriz", paid: true},
              %Attendee{name: ""},
              %Attendee{name: "Caio"}
            ],
            wait_list: [%Attendee{name: "Renata"}]
          )
        )

      assert image == %{
               slug: "volei",
               title: "Vôlei de quinta",
               tag: "Vôlei",
               when: "Qui 10/12 · 19h–22h30",
               place: "Arena Pituba",
               price: "R$ 25 por pessoa",
               spots: "2/4",
               full: false,
               main: [
                 %{name: "Ana Beatriz", paid: true},
                 %{name: "Caio", paid: false},
                 %{name: nil, paid: false},
                 %{name: nil, paid: false}
               ],
               wait_label: "Lista de reserva",
               wait: [%{name: "Renata", paid: false}],
               more: nil
             }
    end

    test "caps the boards at 24 + 6 and sums the rest up in one line" do
      image =
        EventShare.to_image(
          event(main_capacity: 27, main_list: people(27), wait_list: people(8, "W"))
        )

      assert length(image.main) == 24
      assert length(image.wait) == 6
      assert image.spots == "27/27 · lotado"
      assert image.full
      assert image.more == "E mais 3 confirmados e 2 na reserva"
    end

    test "names only the overflowing board" do
      assert EventShare.to_image(event(main_capacity: 25, main_list: people(25))).more ==
               "E mais 1 confirmado"

      assert EventShare.to_image(event(wait_list: people(9, "W"))).more == "E mais 3 na reserva"
    end

    test "leaves the reserves out when the wait list is disabled" do
      image = EventShare.to_image(event(wait_enabled: false, wait_list: people(9)))

      assert image.wait == []
      assert image.more == nil
    end

    test "on a protected event, drops the place and keeps first names only" do
      image =
        EventShare.to_image(
          event(
            password: "segredo",
            local: "Casa da Bia",
            main_list: [%Attendee{name: "Ana Beatriz Souza"}],
            wait_list: [%Attendee{name: "João  Pedro"}]
          )
        )

      assert image.place == nil
      assert [%{name: "Ana"} | _] = image.main
      assert [%{name: "João"}] = image.wait
      refute inspect(image) =~ "segredo"
    end

    test "counts payments on a payments-only event" do
      image =
        EventShare.to_image(
          event(
            status: :payments_only,
            category: "Vôlei",
            main_list: [%Attendee{name: "A", paid: true}, %Attendee{name: "B"}]
          )
        )

      assert image.tag == "Apenas pagamentos"
      assert image.spots == "1/2 pagos"
      refute image.full
    end
  end
end
