defmodule Rolezinho.EventShare do
  @moduledoc """
  The data of the shareable "lineup" image of a single event: the facts up top
  (when, where, price, spots) and a board with up to 24 confirmed slots and
  up to 6 reserves. Whoever does not fit is summed up in one closing line.

      E mais 3 confirmados e 2 na reserva

  The image is meant for social posts, so it never carries a password. A
  password-protected event also leaves its place out and shortens names to
  the first one: the post may travel beyond the people the password is for.

  Dates and times are read in Brasília.
  """

  alias Rolezinho.Event
  alias Rolezinho.Event.Attendee
  alias Rolezinho.Event.Cash

  @typedoc "One slot of the board. An empty main-list slot has `name: nil`."
  @type slot :: %{name: String.t() | nil, paid: boolean()}

  @type image :: %{
          slug: String.t(),
          title: String.t(),
          tag: String.t() | nil,
          when: String.t() | nil,
          place: String.t() | nil,
          price: String.t() | nil,
          spots: String.t(),
          full: boolean(),
          main: [slot()],
          wait_label: String.t(),
          wait: [slot()],
          more: String.t() | nil
        }

  @doc """
  Builds the image data for `event`.

  The main board lists the filled slots first, then the open ones (up to the
  capacity), capped at `main_limit/0`. The reserve board lists the wait list,
  capped at `wait_limit/0`. Set `:protected_group?` to redact an inherited
  private location and shorten names even when the event has no password.
  """
  @spec to_image(Event.t(), keyword()) :: image()
  def to_image(%Event{} = event, opts \\ []) do
    protected? = Event.password_protected?(event) or Keyword.get(opts, :protected_group?, false)
    filled = filled(event.main_list)
    waiting = if event.wait_enabled, do: filled(event.wait_list), else: []
    open = max(event.main_capacity - length(filled), 0)

    main =
      filled
      |> Enum.map(&slot(&1, protected?))
      |> Kernel.++(List.duplicate(%{name: nil, paid: false}, open))
      |> Enum.take(main_limit())

    %{
      slug: event.slug,
      title: String.trim(event.title || ""),
      tag: tag(event),
      when: when_label(event),
      place: place(event, protected?),
      price: Cash.amount_line_text(event),
      spots: spots(event, filled),
      full: full?(event, filled),
      main: main,
      wait_label: wait_label(event),
      wait: waiting |> Enum.take(wait_limit()) |> Enum.map(&slot(&1, protected?)),
      more: more_label(length(filled) - main_limit(), length(waiting) - wait_limit())
    }
  end

  @doc "How many main-list slots fit on the board."
  @spec main_limit() :: pos_integer()
  def main_limit, do: 24

  @doc "How many reserves fit on the board."
  @spec wait_limit() :: pos_integer()
  def wait_limit, do: 6

  defp filled(list), do: Enum.reject(list, &(String.trim(&1.name) == ""))

  defp slot(%Attendee{name: name, paid: paid}, protected?),
    do: %{name: display_name(String.trim(name), protected?), paid: paid}

  defp display_name(name, false = _protected?), do: name
  defp display_name(name, true), do: name |> String.split(~r/\s+/, parts: 2) |> hd()

  defp tag(%Event{status: :payments_only}), do: "Apenas pagamentos"
  defp tag(%Event{status: :maybe}), do: Event.maybe_status_label()

  defp tag(%Event{category: category}) do
    case String.trim(category || "") do
      "" -> nil
      text -> text
    end
  end

  defp place(%Event{}, true = _protected?), do: nil

  defp place(%Event{local: local}, false) do
    case String.trim(local || "") do
      "" -> nil
      text -> text
    end
  end

  defp spots(%Event{status: :payments_only}, filled),
    do: "#{Enum.count(filled, & &1.paid)}/#{length(filled)} pagos"

  defp spots(%Event{} = event, filled) do
    count = "#{length(filled)}/#{event.main_capacity}"
    if full?(event, filled), do: "#{count} · lotado", else: count
  end

  defp full?(%Event{status: :payments_only}, filled),
    do: filled != [] and Enum.all?(filled, & &1.paid)

  defp full?(%Event{main_capacity: capacity}, filled),
    do: capacity > 0 and length(filled) >= capacity

  defp wait_label(%Event{wait_intro: intro}) do
    case String.trim(intro || "") do
      "" -> "Reservas"
      text -> text
    end
  end

  defp more_label(main_extra, wait_extra) when main_extra > 0 and wait_extra > 0,
    do: "E mais #{main_extra} #{confirmed(main_extra)} e #{wait_extra} na reserva"

  defp more_label(main_extra, _wait_extra) when main_extra > 0,
    do: "E mais #{main_extra} #{confirmed(main_extra)}"

  defp more_label(_main_extra, wait_extra) when wait_extra > 0,
    do: "E mais #{wait_extra} na reserva"

  defp more_label(_main_extra, _wait_extra), do: nil

  defp confirmed(1), do: "confirmado"
  defp confirmed(_count), do: "confirmados"

  defp when_label(%Event{starts_at: nil}), do: nil

  defp when_label(%Event{starts_at: starts_at, ends_at: ends_at}) do
    local = local(starts_at)
    day = "#{short_weekday(local)} #{Calendar.strftime(local, "%d/%m")}"

    case ends_at && local(ends_at) do
      %DateTime{} = ends -> "#{day} · #{time(local)}–#{time(ends)}"
      nil -> "#{day} · #{time(local)}"
    end
  end

  # Stored in UTC, read in Brasília (UTC-3, no DST) — the wall clock everyone
  # in the group is reading.
  defp local(%DateTime{} = datetime), do: DateTime.add(datetime, -3 * 3600, :second)

  defp time(%DateTime{hour: hour, minute: 0}), do: "#{hour}h"
  defp time(%DateTime{} = local), do: Calendar.strftime(local, "#{local.hour}h%M")

  defp short_weekday(datetime),
    do: Enum.at(~w(Seg Ter Qua Qui Sex Sáb Dom), Date.day_of_week(datetime) - 1)
end
