defmodule Rolezinho.MultiShareTest do
  use ExUnit.Case, async: true

  alias Rolezinho.Event
  alias Rolezinho.Event.Attendee
  alias Rolezinho.MultiShare

  defp event(attrs) do
    struct!(
      %Event{slug: "role", title: "Rolê", status: :active, main_capacity: 8, main_list: []},
      attrs
    )
  end

  defp attendees(specs),
    do: Enum.map(specs, fn {name, paid} -> %Attendee{name: name, paid: paid} end)

  defp url(%Event{slug: slug}), do: "https://rolezinho.test/r/" <> slug

  describe "to_text/3" do
    test "renders the header and one paragraph per event, in order" do
      events = [
        event(
          slug: "volei",
          title: "Vôlei",
          starts_at: ~U[2026-11-30 22:00:00Z],
          main_capacity: 18,
          main_list: attendees(for i <- 1..13, do: {"P#{i}", false}) ++ [%Attendee{name: ""}]
        ),
        event(
          slug: "cowork",
          title: "Coworking",
          status: :maybe,
          starts_at: ~U[2026-12-02 17:30:00Z],
          main_list: attendees([{"Caio", false}, {"Duda", false}, {"Edu", false}])
        ),
        event(
          slug: "churras",
          title: "Churras",
          status: :payments_only,
          main_capacity: 20,
          main_list: attendees([{"Ana", true}, {"Bia", false}, {"", false}])
        )
      ]

      assert MultiShare.to_text(events, &url/1) == """
             Rolezinhos ativos

             * 30/11 (Segunda-feira) 19h - Vôlei (13 de 18 vagas): https://rolezinho.test/r/volei

             * 02/12 (Quarta-feira) 14h30 - Coworking (Averiguando Resenha: 3 de 8 vagas): https://rolezinho.test/r/cowork

             * Churras (Apenas pagamentos: 1 de 2 pagos): https://rolezinho.test/r/churras
             """
    end

    test "writes early hours without a leading zero" do
      text = MultiShare.to_text([event(starts_at: ~U[2026-12-14 09:05:00Z])], &url/1)

      assert text =~ "* 14/12 (Segunda-feira) 6h05 - Rolê"
    end

    test "reads the date in Brasília, not UTC" do
      text = MultiShare.to_text([event(starts_at: ~U[2026-12-01 01:00:00Z])], &url/1)

      assert text =~ "* 30/11 (Segunda-feira) 22h - Rolê"
    end

    test "an empty selection renders only the header" do
      assert MultiShare.to_text([], &url/1) == "Rolezinhos ativos\n\n"
    end
  end

  describe "to_text/3 :include_password" do
    setup do
      %{
        events: [
          event(slug: "locked", title: "Trancado", password: "fofoca"),
          event(slug: "open", title: "Aberto")
        ]
      }
    end

    test "appends the password only to protected events", %{events: events} do
      text = MultiShare.to_text(events, &url/1, include_password: true)

      assert text =~
               "* Trancado (0 de 8 vagas): https://rolezinho.test/r/locked Senha: fofoca\n"

      assert text =~ "* Aberto (0 de 8 vagas): https://rolezinho.test/r/open\n"
    end

    test "leaves passwords out by default", %{events: events} do
      refute MultiShare.to_text(events, &url/1) =~ "fofoca"
    end
  end

  describe "to_image_days/1" do
    test "groups events by day, with title, place, time and count" do
      days =
        MultiShare.to_image_days([
          event(
            title: "  Vôlei ",
            local: "Quadra do Ibirapuera",
            starts_at: ~U[2026-11-30 22:00:00Z],
            main_capacity: 18,
            main_list: attendees([{"Ana", false}, {"Bia", true}, {" ", false}])
          ),
          event(title: "Board games", starts_at: ~U[2026-12-01 00:30:00Z]),
          event(title: "Coworking", starts_at: ~U[2026-12-02 17:00:00Z])
        ])

      assert [
               %{
                 date: "30/11 · Segunda-feira",
                 rows: [
                   %{
                     title: "Vôlei",
                     place: "Quadra do Ibirapuera",
                     time: "19h",
                     count: 2,
                     total: 18,
                     tag: nil
                   },
                   %{title: "Board games", time: "21h30"}
                 ]
               },
               %{date: "02/12 · Quarta-feira", rows: [%{title: "Coworking", time: "14h"}]}
             ] = days
    end

    test "orders days by date and puts undated events last" do
      days =
        MultiShare.to_image_days([
          event(title: "Sem dia"),
          event(title: "Depois", starts_at: ~U[2026-12-10 22:00:00Z]),
          event(title: "Antes", starts_at: ~U[2026-12-01 22:00:00Z])
        ])

      assert Enum.map(days, & &1.date) == ["01/12 · Terça-feira", "10/12 · Quinta-feira", nil]
      assert [%{rows: [%{title: "Sem dia", time: nil}]}] = Enum.take(days, -1)
    end

    test "payments-only counts paid over filled and carries a tag" do
      [%{rows: [row]}] =
        MultiShare.to_image_days([
          event(
            status: :payments_only,
            main_capacity: 20,
            main_list: attendees([{"Ana", true}, {"Bia", false}, {"", false}])
          )
        ])

      assert {row.count, row.total, row.tag} == {1, 2, "Apenas pagamentos"}
    end

    test "the tentative status carries its label as the tag" do
      [%{rows: [row]}] = MultiShare.to_image_days([event(status: :maybe)])

      assert row.tag == "Averiguando Resenha"
    end

    test "a password-protected event keeps its place and password out" do
      days =
        MultiShare.to_image_days([
          event(password: "fofoca", local: "Casa da Ana", title: "Trancado")
        ])

      assert [%{rows: [%{place: nil}]}] = days
      refute inspect(days) =~ "fofoca"
    end
  end
end
