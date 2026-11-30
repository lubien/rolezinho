defmodule Rolezinho.MultiShare do
  @moduledoc """
  Bundles several events into one thing an organizer can share: a text for a
  group chat (`to_text/3`) or the data for an image for social posts
  (`to_image_days/1`).

      Rolezinhos ativos

      * 30/11 (Segunda-feira) 19h - Vôlei (13 de 18 vagas): https://rolezinho.lubien.dev/r/volei

      * 02/12 (Quarta-feira) 14h - Coworking (Averiguando Resenha: 3 de 8 vagas): https://rolezinho.lubien.dev/r/coworking

      * Churras (Apenas pagamentos: 11 de 12 pagos): https://rolezinho.lubien.dev/r/churras

  Each event carries a count: filled/capacity, except `:payments_only`, which
  shows paid/filled — once signups close, what matters is who still owes.
  Dates and times are read in Brasília.
  """

  alias Rolezinho.Event

  @doc """
  Renders the message for `events`, in the given order.

  `url_fun` turns an event into its public URL.

  Opts:

    * `:include_password` — when true, password-protected events get a
      `Senha: <password>` suffix on their line.
  """
  @spec to_text([Event.t()], (Event.t() -> String.t()), keyword()) :: String.t()
  def to_text(events, url_fun, opts \\ []) when is_list(events) do
    include_password? = Keyword.get(opts, :include_password, false)
    lines = Enum.map(events, &line(&1, url_fun.(&1), include_password?))

    Enum.join([title(), "" | Enum.intersperse(lines, "")], "\n") <> "\n"
  end

  defp title, do: "Rolezinhos ativos"

  defp line(%Event{} = event, url, include_password?) do
    base =
      "* #{text_prefix(event)}#{String.trim(event.title || "")} (#{text_count(event)}): #{url}"

    if include_password? and Event.password_protected?(event),
      do: "#{base} Senha: #{event.password}",
      else: base
  end

  defp text_prefix(%Event{starts_at: nil}), do: ""

  defp text_prefix(%Event{starts_at: starts_at}) do
    local = local(starts_at)
    "#{Calendar.strftime(local, "%d/%m")} (#{weekday(local)}) #{time(local)} - "
  end

  defp text_count(%Event{status: :payments_only} = event) do
    {paid, filled} = count(event)
    "Apenas pagamentos: #{paid} de #{filled} pagos"
  end

  defp text_count(%Event{status: :maybe} = event),
    do: "#{Event.maybe_status_label()}: #{vagas(event)}"

  defp text_count(%Event{} = event), do: vagas(event)

  defp vagas(%Event{} = event) do
    {filled, capacity} = count(event)
    "#{filled} de #{capacity} vagas"
  end

  @typedoc "One event in the shareable image."
  @type image_row :: %{
          title: String.t(),
          place: String.t() | nil,
          time: String.t() | nil,
          count: non_neg_integer(),
          total: non_neg_integer(),
          tag: String.t() | nil
        }

  @typedoc "One day of the shareable image: its label (`nil` for undated events) and rows."
  @type image_day :: %{date: String.t() | nil, rows: [image_row()]}

  @doc """
  The data of the shareable image for `events`, grouped by day.

  Days come in date order, with undated events in a final group whose `date`
  is `nil`; events keep their given order inside a day.

  The count follows the text. The image is meant for public posts, so it never
  carries a password — and a password-protected event leaves its place out
  too, since the place is part of what the password gates.
  """
  @spec to_image_days([Event.t()]) :: [image_day()]
  def to_image_days(events) when is_list(events) do
    events
    |> Enum.group_by(&local_date/1)
    |> Enum.sort_by(fn {date, _} -> date end, &date_order/2)
    |> Enum.map(fn {date, day_events} ->
      %{date: day_label(date), rows: Enum.map(day_events, &image_row/1)}
    end)
  end

  defp local_date(%Event{starts_at: nil}), do: nil
  defp local_date(%Event{starts_at: starts_at}), do: starts_at |> local() |> DateTime.to_date()

  defp date_order(nil, _other), do: false
  defp date_order(_date, nil), do: true
  defp date_order(left, right), do: Date.compare(left, right) != :gt

  defp day_label(nil), do: nil
  defp day_label(%Date{} = date), do: "#{Calendar.strftime(date, "%d/%m")} · #{weekday(date)}"

  defp image_row(%Event{} = event) do
    {count, total} = count(event)

    %{
      title: String.trim(event.title || ""),
      place: image_place(event),
      time: event.starts_at && event.starts_at |> local() |> time(),
      count: count,
      total: total,
      tag: image_tag(event.status)
    }
  end

  defp image_place(%Event{} = event) do
    place = String.trim(event.local || "")
    if place == "" or Event.password_protected?(event), do: nil, else: place
  end

  defp image_tag(:payments_only), do: "Apenas pagamentos"
  defp image_tag(:maybe), do: Event.maybe_status_label()
  defp image_tag(_status), do: nil

  defp count(%Event{status: :payments_only} = event) do
    filled = filled(event)
    {Enum.count(filled, & &1.paid), length(filled)}
  end

  defp count(%Event{} = event), do: {length(filled(event)), event.main_capacity}

  defp filled(%Event{main_list: list}), do: Enum.reject(list, &(String.trim(&1.name) == ""))

  # Stored in UTC, read in Brasília (UTC-3, no DST) — the wall clock everyone
  # in the group is reading.
  defp local(%DateTime{} = starts_at), do: DateTime.add(starts_at, -3 * 3600, :second)

  defp time(%DateTime{hour: hour, minute: 0}), do: "#{hour}h"
  defp time(%DateTime{} = local), do: Calendar.strftime(local, "#{local.hour}h%M")

  defp weekday(date), do: Enum.at(weekday_names(), Date.day_of_week(date) - 1)

  defp weekday_names,
    do: ~w(Segunda-feira Terça-feira Quarta-feira Quinta-feira Sexta-feira Sábado Domingo)
end
