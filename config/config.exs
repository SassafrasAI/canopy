import Config

config :scenic, :assets, module: Canopy.Assets

config :canopy, :viewport,
  name: :main_viewport,
  size: {1200, 800},
  theme: :dark,
  default_scene: Canopy.Scene.Home,
  drivers: [
    [
      module: Scenic.Driver.Local,
      name: :local,
      window: [resizeable: true, title: "sassafras ai — canopy"],
      on_close: :stop_system
    ]
  ]

config :canopy,
  ollama_url: "http://127.0.0.1:11434",
  proxy_port: 11435

import_config "#{config_env()}.exs"
