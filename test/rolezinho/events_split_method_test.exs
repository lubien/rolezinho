defmodule Rolezinho.EventsSplitMethodTest do
  use Rolezinho.DataCase, async: true

  alias Rolezinho.Event
  alias Rolezinho.Events

  defp create(overrides) do
    params =
      Map.merge(
        %{
          "title" => "Rolê",
          "slug" => "sm-#{System.unique_integer([:positive])}",
          "main_size" => "3",
          "wait_size" => "0"
        },
        overrides
      )

    {:ok, event} = Events.create(params, admin?: true)
    event
  end

  describe "attendance only" do
    test "ignores stale payment fields and never counts anyone as owing" do
      event =
        create(%{
          "split_method" => "no_payment",
          "price" => "15",
          "total" => "300",
          "pix_key" => "invalid"
        })

      assert {:ok, event, _} = Events.add_party(event, "Ana", 1, participant_id: "tok")
      assert event.split_method == :no_payment
      assert is_nil(event.price_cents)
      assert is_nil(event.total_cents)
      assert is_nil(event.pix_key)
      assert is_nil(event.pix_key_type)

      assert %{debtors: [], total_count: 0, missing_cents: 0, expected_cents: 0} =
               Event.Cash.summary(event)

      refute Event.Cash.outstanding?(event)
      refute Event.Cash.reminder_text(event)
      refute Event.Cash.amount_line_text(event)
      assert Event.to_text(event) =~ "Ana"
      refute Event.to_text(event) =~ "R$"
      refute Event.Policy.can_toggle_paid?(event, hd(event.main_list), admin?: true)
      assert {:error, %{split_method: _}} = Events.toggle_paid_main(event, 1)
      assert {:error, %{split_method: _}} = Events.set_contribution(event, 1, %{"amount" => "10"})
      assert {:error, %{split_method: _}} = Events.set_status(event, :payments_only)

      assert {:ok, updated} =
               Events.apply_chat_update(event, %{main: %{1 => %{"name" => "Ana", "paid" => true}}})

      refute hd(updated.main_list).paid
    end

    test "keeps legacy unpriced events payable and protects payments made during editing" do
      event = create(%{})
      {:ok, event, _} = Events.add_party(event, "Ana", 1, participant_id: "tok")
      assert event.split_method == :per_person
      assert {:ok, paid} = Events.toggle_paid_main(event, 1)

      assert {:error, %{split_method: _}} =
               Events.update_payment(event, %{"split_method" => "no_payment"})

      assert hd(Events.find(paid.slug).main_list).paid
    end

    test "a stale payment screen cannot restore a disabled payment method" do
      event = create(%{"price" => "15"})
      {:ok, event, _} = Events.add_party(event, "Ana", 1, participant_id: "tok")
      assert {:ok, free} = Events.update_payment(event, %{"split_method" => "no_payment"})
      assert {:error, _} = Events.toggle_paid_main(event, 1)
      assert Events.find(event.slug).split_method == :no_payment

      assert {:ok, paid} =
               Events.update_payment(free, %{"split_method" => "per_person", "price" => "25"})

      assert paid.price_cents == 2500
      assert Event.Cash.outstanding?(paid)
    end

    test "preserves settlement history" do
      event = create(%{"split_method" => "settle_up"})
      {:ok, event, _} = Events.add_party(event, "Ana", 1, participant_id: "tok")
      {:ok, event} = Events.set_contribution(event, 1, %{"amount" => "10"})

      assert {:error, %{split_method: _}} =
               Events.update_full_details(event, %{
                 "title" => "Rolê",
                 "split_method" => "no_payment"
               })

      assert hd(Events.find(event.slug).main_list).contributed_cents == 1000
    end
  end

  describe "create/2" do
    test "defaults to :per_person" do
      assert create(%{"price" => "15"}).split_method == :per_person
    end

    test "stores the method and the total" do
      event = create(%{"split_method" => "total_split", "total" => "300"})

      assert event.split_method == :total_split
      assert event.total_cents == 30_000
    end

    test "an unknown method falls back to :per_person" do
      assert create(%{"split_method" => "free_money"}).split_method == :per_person
    end
  end

  describe "update_payment/2" do
    test "keeps the method and total when the params leave them out" do
      event = create(%{"split_method" => "total_split", "total" => "300"})

      {:ok, updated} = Events.update_payment(event, %{"price" => ""})

      assert updated.split_method == :total_split
      assert updated.total_cents == 30_000
    end

    test "switches the method" do
      event = create(%{"price" => "15"})

      {:ok, updated} =
        Events.update_payment(event, %{"split_method" => "per_seat", "price" => "15"})

      assert updated.split_method == :per_seat
    end
  end

  describe "to_text/3" do
    test "adds the payment line after the header" do
      event = create(%{"split_method" => "per_seat", "price" => "15"})

      assert Event.to_text(event) =~ "Rolê\n\nR$ 15 por pessoa\n\n3 vagas"
    end

    test "leaves the payment line out with the description" do
      event = create(%{"price" => "15"})

      refute Event.to_text(event, nil, hide_description: true) =~ "por pessoa"
    end

    test "has no payment line for a free event" do
      refute Event.to_text(create(%{})) =~ "por pessoa"
    end
  end

  describe "set_contribution/3" do
    setup do
      event = create(%{"split_method" => "settle_up"})
      {:ok, event, _} = Events.add_party(event, "Ana", 1, participant_id: "tok")
      %{event: event}
    end

    test "parses what the visitor typed", %{event: event} do
      {:ok, event} = Events.set_contribution(event, 1, %{"amount" => "R$ 32,50"})
      assert hd(event.main_list).contributed_cents == 3250
    end

    test "blank clears to zero", %{event: event} do
      {:ok, event} = Events.set_contribution(event, 1, %{"amount" => "200"})
      {:ok, event} = Events.set_contribution(event, 1, %{"amount" => ""})
      assert hd(event.main_list).contributed_cents == 0
    end

    test "rejects garbage and absurd amounts", %{event: event} do
      assert {:error, :invalid_amount} = Events.set_contribution(event, 1, %{"amount" => "muito"})

      assert {:error, :invalid_amount} =
               Events.set_contribution(event, 1, %{"amount" => "100001"})
    end

    test "stores the Pix key as typed", %{event: event} do
      {:ok, event} =
        Events.set_contribution(event, 1, %{"amount" => "200", "pix_key" => " (91) 98493-3238 "})

      assert hd(event.main_list).pix_key == "(91) 98493-3238"
    end

    test "keeps the Pix key when the params leave it out, clears it when blank", %{event: event} do
      {:ok, event} =
        Events.set_contribution(event, 1, %{"amount" => "200", "pix_key" => "ana@x.com"})

      {:ok, event} = Events.set_contribution(event, 1, %{"amount" => "250"})
      assert hd(event.main_list).pix_key == "ana@x.com"

      {:ok, event} = Events.set_contribution(event, 1, %{"amount" => "250", "pix_key" => ""})
      assert hd(event.main_list).pix_key == nil
    end

    test "rejects something that isn't a Pix key", %{event: event} do
      assert {:error, :invalid_pix_key} =
               Events.set_contribution(event, 1, %{"amount" => "200", "pix_key" => "não sei"})

      assert {:error, :invalid_pix_key} =
               Events.set_contribution(event, 1, %{
                 "amount" => "200",
                 "pix_key" => String.duplicate("a", 95) <> "@x.com"
               })
    end
  end
end
