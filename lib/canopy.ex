defmodule Canopy do
  @moduledoc """
  Sassafras AI — Canopy
  Scenic UI that tracks Ollama requests with a clean, institutional aesthetic.
  """

  def start(_type, _args) do
    main_viewport_config = Application.get_env(:canopy, :viewport)

    proxy_port = Application.get_env(:canopy, :proxy_port, 11435)
    ollama_url = Application.get_env(:canopy, :ollama_url, "http://127.0.0.1:11434")

    children = [
      Canopy.Tracker,
      {Canopy.Proxy, [ollama_url: ollama_url, proxy_port: proxy_port]},
      {Scenic, [main_viewport_config]}
    ]

    Supervisor.start_link(children, strategy: :one_for_one)
  end
end
