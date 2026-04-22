import Config

config :logger, :console, format: "[$level] $message\n"

config :canopy,
  ollama_url: "http://127.0.0.1:11434",
  proxy_port: 11435
