defmodule Rolezinho.Repo.Migrations.CreateHomeHiddenEvents do
  @moduledoc """
  A signed-in user's choice to move one of their rolês to the collapsed
  "ocultos" section at the bottom of the home page. Purely cosmetic: it
  changes nothing about the event or anyone else's view of it.

  Both foreign keys cascade delete: a deleted user or event takes its rows
  with it.
  """
  use Ecto.Migration

  def change do
    create table(:home_hidden_events) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :event_id, references(:events, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    # One row per (user, event); the user-side lookup runs on every home
    # render and is served by the leading column of this index.
    create unique_index(:home_hidden_events, [:user_id, :event_id])
  end
end
