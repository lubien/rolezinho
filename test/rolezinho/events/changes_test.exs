defmodule Rolezinho.Events.ChangesTest do
  use ExUnit.Case, async: true

  alias Rolezinho.Event
  alias Rolezinho.Event.Attendee
  alias Rolezinho.Events.Changes

  defp event(overrides \\ %{}) do
    struct!(
      %Event{
        slug: "pelada",
        title: "Pelada",
        main_capacity: 2,
        main_list: [%Attendee{name: "Ana"}, %Attendee{name: ""}],
        wait_list: []
      },
      overrides
    )
  end

  describe "classify/2" do
    test "nothing changed" do
      assert Changes.classify(event(), event()) == []
    end

    test "someone joining or leaving is a queue change" do
      new = event(main_list: [%Attendee{name: "Ana"}, %Attendee{name: "Bia"}])
      assert Changes.classify(event(), new) == ["queue"]
    end

    test "a payment mark or contribution is a payments change" do
      paid = event(main_list: [%Attendee{name: "Ana", paid: true}, %Attendee{name: ""}])
      assert Changes.classify(event(), paid) == ["payments"]

      contributed =
        event(main_list: [%Attendee{name: "Ana", contributed_cents: 500}, %Attendee{name: ""}])

      assert Changes.classify(event(), contributed) == ["payments"]
    end

    test "status and the hidden flag are status changes" do
      assert Changes.classify(event(), event(status: :done)) == ["status"]
      assert Changes.classify(event(), event(hidden: true)) == ["status"]
    end

    test "the payment setup counts as details" do
      assert Changes.classify(event(), event(price_cents: 2000)) == ["details"]
      assert Changes.classify(event(), event(pix_key: "a@b.com")) == ["details"]
    end

    test "texts, place, slug, and password are details" do
      for change <- [[title: "Vôlei"], [local: "Quadra"], [slug: "outra"], [password: "x"]] do
        assert Changes.classify(event(), event(Map.new(change))) == ["details"]
      end
    end

    test "list size is a queue change" do
      assert Changes.classify(event(), event(main_capacity: 3)) == ["queue"]
    end

    test "bookkeeping fields are ignored" do
      new = event(organizer_token: "other", updated_at: ~U[2026-12-13 10:00:00Z])
      assert Changes.classify(event(), new) == []
    end

    test "several kinds at once come back in topic order" do
      new =
        event(
          status: :payments_only,
          title: "Vôlei",
          main_list: [%Attendee{name: "Ana", paid: true}, %Attendee{name: "Bia"}]
        )

      assert Changes.classify(event(), new) == ["queue", "payments", "status", "details"]
    end
  end
end
