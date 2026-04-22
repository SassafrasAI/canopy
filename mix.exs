defmodule Canopy.MixProject do
  use Mix.Project

  def project do
    [
      app: :canopy,
      version: "0.1.0",
      elixir: "~> 1.14",
      build_embedded: true,
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      mod: {Canopy, []},
      extra_applications: [:crypto, :inets, :logger]
    ]
  end

  defp deps do
    [
      {:scenic, "~> 0.11.0"},
      {:scenic_driver_local, "~> 0.11.0"},
      {:jason, "~> 1.4"},
      {:cowboy, "~> 2.10"},
      {:req, "~> 0.5"},
      {:req_llm, "~> 1.10"}
    ]
  end
end
