# Canopy

A real-time monitoring dashboard for [Ollama](https://ollama.com), built with [Scenic](https://github.com/scenicframework/scenic) and Elixir.

Canopy sits as a transparent proxy between your applications and Ollama, tracking every request — tokens, latency, model usage, throughput — and rendering it all in a live GPU-accelerated HUD.

![Elixir](https://img.shields.io/badge/Elixir-~1.14-6E4A7A?logo=elixir)
![Scenic](https://img.shields.io/badge/Scenic-0.11-4B275F)

## What it does

- **Transparent proxy** — Listens on `127.0.0.1:11435` and forwards all traffic to Ollama at `127.0.0.1:11434`. Drop-in replacement: just point your Ollama clients at the proxy port.
- **Live HUD** — A Scenic-rendered dashboard showing model cards, request logs, token throughput graphs, and aggregate stats, all updating at ~20 fps.
- **Request tracking** — Records prompt/generation token counts, durations, model names, and status for up to 200 recent requests.
- **Model inventory** — Auto-discovers installed models from Ollama's `/api/tags` endpoint, with size and family metadata.
- **Graceful degradation** — If the proxy port is unavailable, Canopy runs in monitor-only mode.

## Architecture

```
┌─────────────┐     ┌──────────────────┐     ┌──────────┐
│  Ollama      │────▶│  Canopy Proxy     │────▶│  Ollama  │
│  Clients     │     │  :11435 → :11434 │     │  :11434  │
└─────────────┘     └────────┬─────────┘     └──────────┘
                             │
                    ┌────────▼────────┐
                    │  Canopy Tracker  │
                    │  (GenServer)     │
                    └────────┬────────┘
                             │
                    ┌────────▼────────┐
                    │  Scenic HUD      │
                    │  (GPU-rendered)  │
                    └─────────────────┘
```

### Key modules

| Module | Purpose |
|---|---|
| `Canopy` | Application supervisor — starts Tracker, Proxy, and Scenic viewport |
| `Canopy.Proxy` | Cowboy-based reverse proxy with per-endpoint handlers |
| `Canopy.Proxy.GenerateHandler` | Intercepts `/api/generate`, extracts token/duration metrics |
| `Canopy.Proxy.ChatHandler` | Intercepts `/api/chat`, extracts token/duration metrics |
| `Canopy.Proxy.PassthroughHandler` | Forwards all other endpoints with basic tracking |
| `Canopy.Tracker` | GenServer that aggregates request history and model stats |
| `Canopy.Scene.Home` | Scenic scene — renders the live HUD |

## Getting started

### Prerequisites

- Elixir ~1.14+
- [Ollama](https://ollama.com) running locally on port 11434
- Scenic driver dependencies (see [Scenic setup guide](https://hexdocs.pm/scenic/install_dependencies.html))

### Install and run

```bash
git clone https://github.com/sassafras-ai/canopy.git
cd canopy
mix deps.get
SCENIC_LOCAL_TARGET=glfw iex -S mix
```

Point your Ollama clients at `http://127.0.0.1:11435` instead of the default `11434`.

### Test the proxy

```bash
bash test_proxy.sh
```

This script verifies the proxy is up, tests model listing, generation, and chat endpoints through the proxy, and reports token counts and latencies.

## Configuration

All config lives in `config/`. Key settings:

| Setting | Default | Description |
|---|---|---|
| `ollama_url` | `http://127.0.0.1:11434` | Upstream Ollama server |
| `proxy_port` | `11435` | Port the proxy listens on |

Override via environment variables: `OLLAMA_URL`, `OLLAMA_PROXY_PORT`.

## Brand

Canopy uses the Sassafras AI design system — deep greens, limestone whites, and gold accents. The palette is defined in `Canopy.Scene.Home` and carries through every element of the HUD.

## License

MIT