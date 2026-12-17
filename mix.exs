defmodule Rolezinho.MixProject do
  use Mix.Project

  def project do
    [
      app: :rolezinho,
      version: "0.1.0",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Rolezinho.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:phoenix, "~> 1.8.17"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_html, "~> 4.4"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.15"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:phoenix_live_dashboard, "~> 0.9.1"},
      {:phoenix_storybook, "~> 1.3"},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:tabler_icons,
       github: "tabler/tabler-icons",
       tag: "v3.45.0",
       sparse: "icons",
       app: false,
       compile: false,
       depth: 1},
      {:sobelow, "~> 0.13", only: [:dev, :test], runtime: false},
      {:swoosh, "~> 1.16"},
      {:req, "~> 0.5"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 1.0"},
      {:jason, "~> 1.2"},
      # Password hashing for local (username + senha) auth alongside the
      # GitHub OAuth path. See ADR-0002 for the rationale of adding a
      # second identity provider.
      {:bcrypt_elixir, "~> 4.0"},
      {:dns_cluster, "~> 0.3.1"},
      {:bandit, "~> 1.15"},
      {:html_sanitize_ex, "~> 1.5"},
      {:oban, "~> 2.19"},
      {:web_push_elixir, "~> 0.8.0"},
      {:mdex, "~> 0.14"},
      {:eqrcode, "~> 0.1"},
      # Renders the Open Graph preview card (SVG -> PNG) for link previews in
      # WhatsApp/Telegram, which do not accept SVG images.
      {:resvg, "~> 0.6.0"},
      # Encodes the rolezinho lineup image (`/r/:slug.jpg`) as JPEG; resvg
      # only outputs PNG.
      {:vix, "~> 0.46"},
      # Auth: creation surfaces require GitHub sign-in per ADR-0002. Ueberauth
      # is the canonical Elixir OAuth wrapper; the GitHub strategy is the
      # single provider we support and gates only `/criar` and `/g/criar`.
      {:ueberauth, "~> 0.10"},
      {:ueberauth_github, "~> 0.8"}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["compile", "tailwind rolezinho", "esbuild rolezinho", "esbuild storybook"],
      "assets.deploy": [
        "tailwind rolezinho --minify",
        "esbuild rolezinho --minify",
        "esbuild storybook --minify",
        "phx.digest"
      ],
      precommit: [
        "compile --warnings-as-errors",
        "deps.unlock --unused",
        "format --check-formatted",
        "sobelow",
        "test"
      ]
    ]
  end
end
