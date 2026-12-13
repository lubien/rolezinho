defmodule Rolezinho.Webhooks.Webhook do
  @moduledoc """
  An HTTPS endpoint a signed-in user registers once in their settings and
  then attaches to the rolezinhos they own (`Rolezinho.Webhooks.Subscription`).

  Only `name` and `url` are user input. `user_id` and `secret` are set by
  the context; the lifecycle columns (`verified_at`, `enabled`,
  `auto_disabled_at`, `consecutive_failures`, `last_tested_at`) change only
  through `Rolezinho.Webhooks`.

  The URL and the secret are both bearer secrets — a chat-app webhook URL
  embeds its own token — so neither is ever logged or rendered to anyone
  but the owner.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias Rolezinho.Accounts.User
  alias Rolezinho.Webhooks.UrlGuard

  @type t :: %__MODULE__{}
  @type status :: :untested | :ready | :paused | :auto_disabled

  schema "webhooks" do
    field :name, :string
    field :url, :string
    field :secret, :string, redact: true
    field :enabled, :boolean, default: true
    field :verified_at, :utc_datetime
    field :auto_disabled_at, :utc_datetime
    field :last_tested_at, :utc_datetime
    field :consecutive_failures, :integer, default: 0

    belongs_to :user, User

    timestamps(type: :utc_datetime)
  end

  @doc """
  Casts the user-facing fields. A changed URL drops the webhook back to
  untested: the test proved the *old* endpoint answers, not the new one.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = webhook, attrs) do
    webhook
    |> cast(attrs, [:name, :url])
    |> update_change(:name, &String.trim/1)
    |> update_change(:url, &String.trim/1)
    |> validate_required([:name, :url])
    |> validate_length(:name, max: 80)
    |> validate_length(:url, max: 2000)
    |> validate_change(:url, fn :url, url ->
      case UrlGuard.validate(url) do
        :ok -> []
        {:error, message} -> [url: message]
      end
    end)
    |> reset_verification_on_url_change()
  end

  defp reset_verification_on_url_change(changeset) do
    if changed?(changeset, :url) and changeset.data.id != nil do
      put_change(changeset, :verified_at, nil)
    else
      changeset
    end
  end

  @doc """
  The webhook's lifecycle state, derived from its columns:

    * `:untested` — never passed the test (or its URL changed since).
    * `:auto_disabled` — too many failed deliveries in a row; passing the
      test again brings it back.
    * `:paused` — verified, but switched off by its owner.
    * `:ready` — verified and on; only this state receives deliveries.
  """
  @spec status(t()) :: status()
  def status(%__MODULE__{verified_at: nil, auto_disabled_at: nil}), do: :untested
  def status(%__MODULE__{verified_at: nil}), do: :auto_disabled
  def status(%__MODULE__{enabled: false}), do: :paused
  def status(%__MODULE__{}), do: :ready

  @doc "Whether deliveries may go out to this webhook."
  @spec ready?(t()) :: boolean()
  def ready?(%__MODULE__{} = webhook), do: status(webhook) == :ready
end
