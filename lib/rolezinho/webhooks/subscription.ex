defmodule Rolezinho.Webhooks.Subscription do
  @moduledoc """
  Attaches a `Rolezinho.Webhooks.Webhook` to one subject and picks which
  topics (`Rolezinho.Webhooks.Topic`) it hears about.

  The subject is an event today. The table also carries a `group_id`, held
  to "exactly one subject" by a database check, so group-level webhooks can
  land without reshaping the table.

  `webhook_id`, `event_id`, and `group_id` are never cast: the context sets
  them after checking the caller owns both the webhook and the subject.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias Rolezinho.Event
  alias Rolezinho.Group
  alias Rolezinho.Webhooks.Topic
  alias Rolezinho.Webhooks.Webhook

  @type t :: %__MODULE__{}

  schema "webhook_subscriptions" do
    field :topics, {:array, :string}, default: []
    field :enabled, :boolean, default: true

    belongs_to :webhook, Webhook
    belongs_to :event, Event
    belongs_to :group, Group

    timestamps(type: :utc_datetime)
  end

  @doc "Casts the owner-editable settings: topics and the per-subject pause."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = subscription, attrs) do
    subscription
    |> cast(attrs, [:topics, :enabled])
    |> update_change(:topics, &Topic.normalize/1)
    |> check_constraint(:event_id, name: :exactly_one_subject)
    |> unique_constraint([:webhook_id, :event_id],
      name: :webhook_subscriptions_webhook_id_event_id_index
    )
  end
end
