defmodule Rolezinho.Changelog do
  @moduledoc """
  The user-facing list of what changed, shown at `/novidades`.

  Written by hand on purpose: commit messages are in English and aimed at
  developers, while this page speaks to guests in Portuguese. Add an entry
  when a pull request that a guest would notice is merged. Newest first.
  """

  @type entry :: %{date: Date.t(), title: String.t(), body: String.t(), pr: pos_integer()}

  @spec entries() :: [entry()]
  def entries do
    [
      %{
        date: ~D[2026-12-17],
        title: "Link direto para a imagem do lineup",
        body:
          "Cada rolê tem um link que sempre mostra a imagem atual da lista: é só colocar .jpg no fim, como /r/volei.jpg. Se o rolê tem senha, adicione ?password= com a senha no fim do link.",
        pr: 23
      },
      %{
        date: ~D[2026-12-15],
        title: "Webhooks para quem organiza",
        body:
          "Com login, dá para avisar outro sistema (um bot, uma planilha) quando um rolê seu muda: lista, pagamentos, status ou detalhes. Configure em Preferências.",
        pr: 22
      },
      %{
        date: ~D[2026-12-07],
        title: "Imagem do lineup",
        body:
          "Na hora de compartilhar um rolê, dá para gerar uma imagem com data, local, valor e a lista de confirmados e reservas.",
        pr: 19
      },
      %{
        date: ~D[2026-12-07],
        title: "Criar um rolê ficou mais simples",
        body:
          "Só o nome é obrigatório. Local, data, pagamento e as opções avançadas ficam em cartões opcionais.",
        pr: 9
      },
      %{
        date: ~D[2026-12-07],
        title: "Prévia do link no WhatsApp e no Telegram",
        body:
          "O link de um rolê colado num grupo mostra uma imagem com título, data, vagas e valor.",
        pr: 18
      },
      %{
        date: ~D[2026-12-07],
        title: "Esconder rolês da página inicial",
        body:
          "Com login, você pode mover seus rolês para a seção \"ocultos\" no fim da página inicial.",
        pr: 17
      }
    ]
  end

  @doc "Entries grouped by date, newest date first."
  @spec by_date() :: [{Date.t(), [entry()]}]
  def by_date do
    entries()
    |> Enum.group_by(& &1.date)
    |> Enum.sort_by(fn {date, _} -> date end, {:desc, Date})
  end

  @spec pr_url(pos_integer()) :: String.t()
  def pr_url(number), do: "https://github.com/lubien/rolezinho/pull/#{number}"
end
