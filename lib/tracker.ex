defmodule Canopy.Tracker do
  use GenServer
  require Logger

  def start_link(_), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  def track_request(payload), do: GenServer.cast(__MODULE__, {:track, payload})
  def get_state, do: GenServer.call(__MODULE__, :get_state)
  def get_summary, do: GenServer.call(__MODULE__, :get_summary)
  def get_models, do: GenServer.call(__MODULE__, :get_models)
  def clear, do: GenServer.cast(__MODULE__, :clear)
  def refresh_models, do: GenServer.cast(__MODULE__, :refresh_models)

  @max_history 200

  def init(_) do
    schedule_tick()
    models = fetch_ollama_models()
    {:ok, build_state(models)}
  end

  def handle_cast({:track, payload}, state) do
    model = extract_model(payload)

    req = %{
      id: :crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower),
      model: model,
      method: extract_method(payload),
      path: extract_path(payload),
      timestamp: System.system_time(:millisecond),
      tokens_prompt: extract_prompt_tokens(payload),
      tokens_gen: extract_gen_tokens(payload),
      duration_ms: extract_duration(payload),
      status: extract_status(payload)
    }

    model_stats =
      Map.get(state.model_stats, model, %{count: 0, total_tokens: 0, total_duration: 0})

    model_stats = %{
      model_stats
      | count: model_stats.count + 1,
        total_tokens: model_stats.total_tokens + req.tokens_prompt + req.tokens_gen,
        total_duration: model_stats.total_duration + req.duration_ms
    }

    models =
      if Map.has_key?(state.models, model) do
        state.models
      else
        Map.put(state.models, model, %{size_gb: 0, family: guess_family(model)})
      end

    new_history = [req | state.request_history] |> Enum.take(@max_history)

    {:noreply,
     %{
       state
       | total_requests: state.total_requests + 1,
         total_tokens: state.total_tokens + req.tokens_prompt + req.tokens_gen,
         total_duration: state.total_duration + req.duration_ms,
         request_history: new_history,
         model_stats: Map.put(state.model_stats, model, model_stats),
         models: models,
         recent_requests_per_sec: calc_rps(new_history)
     }}
  end

  def handle_cast(:clear, _), do: {:noreply, build_state(Map.new())}

  def handle_cast(:refresh_models, state) do
    models = fetch_ollama_models()
    {:noreply, %{state | models: Map.merge(state.models, models)}}
  end

  def handle_call(:get_state, _, state), do: {:reply, state, state}

  def handle_call(:get_summary, _, state) do
    summary = %{
      total_requests: state.total_requests,
      total_tokens: state.total_tokens,
      total_duration: state.total_duration,
      models: Map.keys(state.model_stats),
      model_stats: state.model_stats,
      recent_rps: state.recent_requests_per_sec,
      active_connections: state.active_connections
    }

    {:reply, summary, state}
  end

  def handle_call(:get_models, _, state), do: {:reply, Map.keys(state.models), state}

  def handle_info(:tick, state) do
    schedule_tick()
    now = System.system_time(:millisecond)
    active = Enum.count(state.request_history, fn r -> now - r.timestamp < 60_000 end)
    rps = calc_rps(state.request_history)
    {:noreply, %{state | recent_requests_per_sec: rps, active_connections: active}}
  end

  defp build_state(models \\ %{}) do
    %{
      total_requests: 0,
      total_tokens: 0,
      total_duration: 0,
      request_history: [],
      model_stats: %{},
      recent_requests_per_sec: 0.0,
      active_connections: 0,
      models: models
    }
  end

  defp schedule_tick, do: Process.send_after(self(), :tick, 500)

  defp fetch_ollama_models do
    ollama_url = Application.get_env(:canopy, :ollama_url, "http://127.0.0.1:11434")

    case Req.get(ollama_url <> "/api/tags", receive_timeout: 5_000) do
      {:ok, %Req.Response{status: 200, body: %{"models" => models}}} ->
        models
        |> Enum.map(fn m ->
          name = m["name"] || m["model"] || "unknown"
          size_gb = Float.round((m["size"] || 0) / 1_000_000_000, 1)
          family = get_in(m, ["details", "family"]) || guess_family(name)
          {name, %{size_gb: size_gb, family: family}}
        end)
        |> Map.new()

      {:error, reason} ->
        Logger.warning("Cannot reach Ollama at #{ollama_url}/api/tags: #{inspect(reason)}")
        %{}

      _ ->
        Logger.warning("Unexpected response from Ollama /api/tags")
        %{}
    end
  rescue
    e ->
      Logger.warning("Error fetching Ollama models: #{inspect(e)}")
      %{}
  end

  defp guess_family(model) do
    m = String.downcase(model)

    cond do
      String.contains?(m, "llama") -> "llama"
      String.contains?(m, "mistral") -> "mistral"
      String.contains?(m, "mixtral") -> "mixtral"
      String.contains?(m, "code") -> "codellama"
      String.contains?(m, "phi") -> "phi"
      String.contains?(m, "gemma") -> "gemma"
      String.contains?(m, "glm") -> "glm"
      String.contains?(m, "qwen") -> "qwen"
      String.contains?(m, "deepseek") -> "deepseek"
      String.contains?(m, "minimax") -> "minimax"
      String.contains?(m, "kimi") -> "kimi"
      String.contains?(m, "llava") -> "llava"
      String.contains?(m, "starcoder") -> "starcoder"
      String.contains?(m, "dolphin") -> "dolphin"
      String.contains?(m, "solar") -> "solar"
      String.contains?(m, "command") -> "command-r"
      String.contains?(m, "nomic") -> "nomic"
      true -> "other"
    end
  end

  defp calc_rps(history) do
    now = System.system_time(:millisecond)
    recent = Enum.count(history, fn r -> now - r.timestamp < 10_000 end)
    recent / 10.0
  end

  defp extract_model(%{"model" => m}), do: m
  defp extract_model(%{model: m}), do: m
  defp extract_model(_), do: "unknown"

  defp extract_method(%{"method" => m}), do: m
  defp extract_method(%{method: m}), do: m
  defp extract_method(_), do: "POST"

  defp extract_path(%{"path" => p}), do: p
  defp extract_path(%{path: p}), do: p
  defp extract_path(_), do: "/api/generate"

  defp extract_prompt_tokens(%{"prompt_eval_count" => c}), do: c || 0
  defp extract_prompt_tokens(%{prompt_eval_count: c}), do: c || 0
  defp extract_prompt_tokens(_), do: 0

  defp extract_gen_tokens(%{"eval_count" => c}), do: c || 0
  defp extract_gen_tokens(%{eval_count: c}), do: c || 0
  defp extract_gen_tokens(_), do: 0

  defp extract_duration(%{"total_duration" => d}), do: div(d || 0, 1_000_000)
  defp extract_duration(%{total_duration: d}), do: div(d || 0, 1_000_000)
  defp extract_duration(_), do: 0

  defp extract_status(%{"status" => s}), do: s
  defp extract_status(%{status: s}), do: s
  defp extract_status(_), do: "ok"
end
