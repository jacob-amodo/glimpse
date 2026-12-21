defmodule Glimpse.MixProject do
  use Mix.Project

  def project do
    [
      app: :glimpse,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      compilers: Mix.compilers() ++ [:swift],
      # Native window helpers: executable name => source folder. Every helper is
      # also compiled with native/Shared. See Mix.Tasks.Compile.Swift.
      swift_helpers: [
        {"image-glimpse", "native/ImageGlimpse"},
        {"web-glimpse", "native/WebGlimpse"},
        {"video-glimpse", "native/VideoGlimpse"},
        {"transcript-glimpse", "native/TranscriptGlimpse"},
        {"email-glimpse", "native/EmailGlimpse"},
        {"map-glimpse", "native/MapGlimpse"},
        {"vim-glimpse", "native/VimGlimpse"},
        {"model-glimpse", "native/ModelGlimpse"},
        {"drawing-glimpse", "native/DrawingGlimpse"},
        {"agenda-glimpse", "native/AgendaGlimpse"}
      ],
      escript: [main_module: Glimpse.CLI, path: "_build/escript/glimpse", app: nil],
      releases: [glimpse: [include_executables_for: [:unix]]],
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      aliases: aliases(),
      dialyzer: [
        # Keep PLTs in the project so CI and every worktree can cache them.
        plt_local_path: "priv/plts",
        plt_core_path: "priv/plts",
        plt_add_apps: [:mix, :ex_unit],
        flags: [:error_handling, :extra_return, :missing_return, :underspecs]
      ]
    ]
  end

  def cli do
    [preferred_envs: [check: :test]]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :inets, :ssl, :crypto, :public_key],
      mod: {Glimpse.Application, []}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ]
  end

  # `mix check` runs everything CI and the pre-commit hook run.
  defp aliases do
    [
      check: [
        "format --check-formatted",
        "compile --warnings-as-errors --force",
        "credo --strict",
        "dialyzer",
        "test"
      ]
    ]
  end
end
