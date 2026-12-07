defmodule Rolezinho.Accounts.HomeHiddenEvent do
  @moduledoc """
  A signed-in user's choice to collapse one of their rolês into the
  "ocultos" section at the bottom of the home page.

  Cosmetic only: the event, its lists, and every other viewer are
  unaffected. The row also keeps the event unchecked by default in the
  home's multi share sheet.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Rolezinho.Accounts.User
  alias Rolezinho.Event

  schema "home_hidden_events" do
    belongs_to :user, User
    belongs_to :event, Event

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @type t :: %__MODULE__{
          id: integer() | nil,
          user_id: integer() | nil,
          event_id: integer() | nil
        }

  @doc false
  def changeset(hidden, attrs) do
    hidden
    |> cast(attrs, [:user_id, :event_id])
    |> validate_required([:user_id, :event_id])
    |> unique_constraint([:user_id, :event_id])
  end
end
