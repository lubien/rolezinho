defmodule Rolezinho.Repo.Migrations.CreateWebhooks do
  use Ecto.Migration

  def change do
    create table(:webhooks) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :url, :text, null: false
      add :secret, :string, null: false
      add :enabled, :boolean, null: false, default: true
      add :verified_at, :utc_datetime
      add :auto_disabled_at, :utc_datetime
      add :last_tested_at, :utc_datetime
      add :consecutive_failures, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create index(:webhooks, [:user_id])

    # A subscription targets exactly one subject. Only events exist today;
    # `group_id` is reserved for group-level webhooks.
    create table(:webhook_subscriptions) do
      add :webhook_id, references(:webhooks, on_delete: :delete_all), null: false
      add :event_id, references(:events, on_delete: :delete_all)
      add :group_id, references(:groups, on_delete: :delete_all)
      add :topics, {:array, :string}, null: false, default: []
      add :enabled, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create constraint(:webhook_subscriptions, :exactly_one_subject,
             check: "(event_id IS NOT NULL)::int + (group_id IS NOT NULL)::int = 1"
           )

    create unique_index(:webhook_subscriptions, [:webhook_id, :event_id],
             where: "event_id IS NOT NULL"
           )

    create unique_index(:webhook_subscriptions, [:webhook_id, :group_id],
             where: "group_id IS NOT NULL"
           )

    create index(:webhook_subscriptions, [:event_id])
    create index(:webhook_subscriptions, [:group_id])

    create table(:webhook_deliveries) do
      add :webhook_id, references(:webhooks, on_delete: :delete_all), null: false
      add :type, :string, null: false
      add :event_slug, :string
      add :state, :string, null: false
      add :attempts, :integer, null: false, default: 0
      add :response_status, :integer
      add :error, :string

      timestamps(type: :utc_datetime)
    end

    create index(:webhook_deliveries, [:webhook_id, :inserted_at])
  end
end
