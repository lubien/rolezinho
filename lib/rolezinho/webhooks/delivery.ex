defmodule Rolezinho.Webhooks.Delivery do
  @moduledoc """
  One row per delivery (not per attempt), kept so the owner can see why a
  webhook is failing. Only the most recent few per webhook are kept
  (`Rolezinho.Webhooks.max_logged_deliveries/0`).

  The row stores the outcome — never the body, the URL, or the response
  body — so the log cannot leak the payload or the endpoint's secrets.
  """
  use Ecto.Schema

  alias Rolezinho.Webhooks.Webhook

  @type t :: %__MODULE__{}

  schema "webhook_deliveries" do
    field :type, :string
    field :event_slug, :string
    field :state, Ecto.Enum, values: [:pending, :succeeded, :failed, :skipped]
    field :attempts, :integer, default: 0
    field :response_status, :integer
    field :error, :string

    belongs_to :webhook, Webhook

    timestamps(type: :utc_datetime)
  end
end
