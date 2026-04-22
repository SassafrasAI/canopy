defmodule Canopy.Scene.Home do
  use Scenic.Scene
  require Logger

  alias Scenic.Graph
  import Scenic.Primitives

  # ── Sassafras AI Brand Identity Palette ──
  # Primary: Space Grotesk (headlines/metrics), Secondary: Inter (body)
  # Scenic uses atom font references; :roboto_mono serves the geometric role
  @font_mono :roboto_mono
  @font :roboto

  # Primary Palette
  # Deep Root #1A2421
  @bg {26, 36, 33, 255}
  # Deep Root w/ alpha
  @panel_bg {26, 36, 33, 220}
  # Limestone #F4F5F0
  @limestone {244, 245, 240, 255}
  # Tech Gray #8E9A96
  @tech_gray {142, 154, 150, 255}
  # Sassafras Gold #FFB800
  @accent {255, 184, 0, 255}
  # Tech Gray for secondary text
  @text_dim {142, 154, 150, 160}
  # Error red
  @error {200, 60, 60, 255}
  # Tech Gray very subtle for bar backgrounds
  @bar_bg {142, 154, 150, 40}
  # Tech Gray subtle for borders
  @border {142, 154, 150, 80}
  # Slightly lighter Deep Root for cards
  @card_bg {32, 42, 38, 180}
  @top_bar_bg {26, 36, 33, 255}
  @status_bg {26, 36, 33, 240}

  @max_models 10
  @max_log 12
  @card_h 52
  @card_gap 8

  def init(scene, _param, _opts) do
    {width, height} = scene.viewport.size

    tracker_state =
      try do
        Canopy.Tracker.get_state()
      rescue
        _ -> default_tracker_state()
      end

    model_names = Map.keys(tracker_state.models) |> Enum.sort()

    graph = build_hud(width, height, model_names)

    scene =
      scene
      |> assign(width: width, height: height)
      |> assign(tick: 0)
      |> assign(tracker_state: tracker_state)
      |> assign(model_names: model_names)
      |> assign(graph: graph)
      |> push_graph(graph)

    schedule_anim()
    schedule_tracker_poll()

    {:ok, scene}
  end

  def handle_info(:animate, scene) do
    tick = scene.assigns[:tick] + 1
    tracker_state = scene.assigns[:tracker_state]
    width = scene.assigns[:width]
    height = scene.assigns[:height]
    model_names = scene.assigns[:model_names]

    graph = scene.assigns[:graph]
    graph = modify_hud(graph, tracker_state, tick, width, height, model_names)

    scene =
      scene
      |> assign(tick: tick)
      |> assign(graph: graph)
      |> push_graph(graph)

    schedule_anim()
    {:noreply, scene}
  end

  def handle_info(:poll_tracker, scene) do
    state =
      try do
        Canopy.Tracker.get_state()
      rescue
        _ -> scene.assigns[:tracker_state]
      end

    current_models = scene.assigns[:model_names]
    tracker_models = Map.keys(state.models) |> Enum.sort()
    needs_rebuild = MapSet.new(current_models) != MapSet.new(tracker_models)

    scene =
      if needs_rebuild do
        width = scene.assigns[:width]
        height = scene.assigns[:height]
        graph = build_hud(width, height, tracker_models)

        scene
        |> assign(model_names: tracker_models)
        |> assign(tracker_state: state)
        |> assign(graph: graph)
        |> push_graph(graph)
      else
        assign(scene, tracker_state: state)
      end

    schedule_tracker_poll()
    {:noreply, scene}
  rescue
    _ ->
      schedule_tracker_poll()
      {:noreply, scene}
  end

  def handle_input(_event, _context, scene), do: {:noreply, scene}

  # ─── Build HUD Layout (Sassafras AI Brand) ───────────────────────────

  defp build_hud(width, height, model_names) do
    panel_w = div(width, 3)
    panel_x = 8
    log_x = panel_w + 20

    graph =
      Graph.build(font: @font, font_size: 14)
      |> rect({width, height}, fill: @bg)
      |> draw_top_bar(width)
      |> draw_left_panel(panel_w, height, model_names, panel_x)
      |> draw_right_panel(log_x, width, height, model_names)
      |> draw_status_bar(width, height)

    graph
  end

  defp draw_top_bar(graph, width) do
    graph
    |> rect({width, 56}, fill: @top_bar_bg, id: :top_bar_bg)
    |> rect({width, 1}, fill: @border, translate: {0, 55}, id: :top_bar_line)
    |> text("canopy",
      font: @font_mono,
      font_size: 22,
      fill: @limestone,
      id: :top_title,
      translate: {16, 44}
    )
    |> text("",
      font: @font_mono,
      font_size: 12,
      fill: @text_dim,
      id: :stat_reqs,
      translate: {0, 0}
    )
    |> text("",
      font: @font_mono,
      font_size: 12,
      fill: @text_dim,
      id: :stat_tokens,
      translate: {0, 0}
    )
    |> text("", font: @font_mono, font_size: 12, fill: @accent, id: :stat_rps, translate: {0, 0})
    |> text("",
      font: @font_mono,
      font_size: 12,
      fill: @accent,
      id: :stat_live,
      translate: {0, 0}
    )
  end

  defp draw_left_panel(graph, panel_w, height, model_names, panel_x) do
    top_y = 64
    panel_h = height - 64 - 32

    graph
    |> rect({panel_w, panel_h},
      fill: @panel_bg,
      stroke: {1, @border},
      translate: {panel_x, top_y},
      id: :left_panel_bg
    )
    |> text("MODELS",
      font: @font_mono,
      font_size: 10,
      fill: @tech_gray,
      id: :models_header,
      translate: {panel_x + 12, top_y + 18}
    )
    |> add_model_cards(model_names, panel_x + 12, top_y + 34, panel_w - 24)
  end

  defp add_model_cards(graph, model_names, x, start_y, card_w) do
    model_names_padded = pad_to(model_names, @max_models)

    Enum.reduce(Enum.with_index(model_names_padded), graph, fn {model, idx}, acc ->
      y = start_y + idx * (@card_h + @card_gap)

      card_bg_id = {:card_bg, idx}
      card_border_id = {:card_border, idx}
      name_id = {:card_name, idx}
      detail_id = {:card_detail, idx}
      bar_bg_id = {:card_bar_bg, idx}
      bar_id = {:card_bar, idx}
      status_id = {:card_status, idx}

      name_text = if model, do: short_model(model), else: ""

      acc
      |> rect({card_w, @card_h},
        fill: @card_bg,
        stroke: {1, @border},
        id: card_bg_id,
        translate: {x, y}
      )
      |> line({{x, y + @card_h}, {x + card_w, y + @card_h}},
        stroke: {0.5, @border},
        id: card_border_id
      )
      |> text(name_text,
        font: @font_mono,
        font_size: 12,
        fill: @limestone,
        id: name_id,
        translate: {x + 10, y + 16}
      )
      |> text("",
        font: @font,
        font_size: 10,
        fill: @text_dim,
        id: detail_id,
        translate: {x + 10, y + 30}
      )
      |> rect({card_w - 20, 4}, fill: @bar_bg, id: bar_bg_id, translate: {x + 10, y + 40})
      |> rect({1, 4}, fill: @accent, id: bar_id, translate: {x + 10, y + 40})
      |> text("",
        font: @font,
        font_size: 9,
        fill: @text_dim,
        id: status_id,
        translate: {x + 10, y + 48}
      )
    end)
  end

  defp draw_right_panel(graph, log_x, width, _height, _model_names) do
    log_panel_w = width - log_x - 8
    top_y = 64

    graph
    |> rect({log_panel_w, 230},
      fill: @panel_bg,
      stroke: {1, @border},
      translate: {log_x, top_y},
      id: :right_panel_bg
    )
    |> text("REQUEST LOG",
      font: @font_mono,
      font_size: 10,
      fill: @tech_gray,
      id: :log_header,
      translate: {log_x + 12, top_y + 18}
    )
    |> add_log_rows(log_x + 12, top_y + 34)
    |> draw_token_graph(log_x, top_y + 250, log_panel_w)
  end

  defp add_log_rows(graph, x, start_y) do
    Enum.reduce(0..(@max_log - 1), graph, fn idx, acc ->
      y = start_y + idx * 16

      acc
      |> text("",
        font: @font,
        font_size: 9,
        fill: @text_dim,
        id: {:log_time, idx},
        translate: {x, y}
      )
      |> text("",
        font: @font,
        font_size: 9,
        fill: @limestone,
        id: {:log_method, idx},
        translate: {x + 60, y}
      )
      |> text("",
        font: @font,
        font_size: 9,
        fill: @limestone,
        id: {:log_model, idx},
        translate: {x + 110, y}
      )
      |> text("",
        font: @font,
        font_size: 9,
        fill: @accent,
        id: {:log_tokens, idx},
        translate: {x + 230, y}
      )
      |> text("",
        font: @font,
        font_size: 9,
        fill: @text_dim,
        id: {:log_dur, idx},
        translate: {x + 300, y}
      )
    end)
  end

  defp draw_token_graph(graph, x, top_y, panel_w) do
    graph
    |> rect({panel_w, 180},
      fill: @panel_bg,
      stroke: {1, @border},
      translate: {x, top_y},
      id: :token_graph_bg
    )
    |> text("TOKEN THROUGHPUT",
      font: @font_mono,
      font_size: 10,
      fill: @tech_gray,
      id: :token_header,
      translate: {x + 12, top_y + 18}
    )
    |> rect({panel_w - 24, 100},
      fill: {26, 36, 33, 255},
      stroke: {0.5, @border},
      translate: {x + 12, top_y + 30},
      id: :token_graph_area
    )
    |> text("",
      font: @font,
      font_size: 8,
      fill: @text_dim,
      id: :token_y_label,
      translate: {x + 12, top_y + 28}
    )
    |> add_token_bars(x + 16, top_y + 30)
  end

  defp add_token_bars(graph, x, y) do
    Enum.reduce(0..19, graph, fn idx, acc ->
      bar_x = x + idx * 14

      acc
      |> rect({10, 1}, fill: @bar_bg, id: {:token_bar, idx}, translate: {bar_x, y + 96})
      |> rect({10, 1}, fill: @accent, id: {:token_fill, idx}, translate: {bar_x, y + 96})
    end)
  end

  defp draw_status_bar(graph, width, height) do
    graph
    |> rect({width, 32}, fill: @status_bg, id: :status_bg)
    |> rect({width, 1}, fill: @border, translate: {0, height - 32}, id: :status_line)
    |> text("",
      font: @font,
      font_size: 10,
      fill: @tech_gray,
      id: :status_text,
      translate: {10, height - 12}
    )
  end

  # ─── Modify HUD (called every frame) ─────────────────────────────────

  defp modify_hud(graph, state, tick, width, height, model_names) do
    panel_w = div(width, 3)
    log_x = panel_w + 20

    graph
    |> modify_top_stats(state, width)
    |> modify_model_cards(state, model_names, panel_w)
    |> modify_log_rows(state, log_x)
    |> modify_token_graph(state, log_x)
    |> modify_status_bar(state, tick, width, height)
    |> Graph.modify(:top_title, fn p ->
      text(p, "canopy", fill: @limestone)
    end)
    |> Graph.modify(
      :token_y_label,
      &text(&1, "tok/s", translate: {log_x + 14, 300})
    )
  end

  defp modify_top_stats(graph, state, width) do
    graph
    |> Graph.modify(
      :stat_reqs,
      &text(&1, "REQS #{state.total_requests}", translate: {width - 360, 44}, fill: @limestone)
    )
    |> Graph.modify(
      :stat_tokens,
      &text(&1, "TOK #{format_number(state.total_tokens)}",
        translate: {width - 260, 44},
        fill: @limestone
      )
    )
    |> Graph.modify(
      :stat_rps,
      &text(&1, "#{Float.round(state.recent_requests_per_sec, 1)} req/s",
        translate: {width - 160, 44},
        fill: @accent
      )
    )
    |> Graph.modify(
      :stat_live,
      &text(&1, "● #{state.active_connections}", translate: {width - 60, 44}, fill: @accent)
    )
  end

  defp modify_model_cards(graph, state, model_names, panel_w) do
    panel_x = 8
    card_w = panel_w - 24
    padded = pad_to(model_names, @max_models)

    Enum.reduce(Enum.with_index(padded), graph, fn {model, idx}, acc ->
      y = 98 + idx * (@card_h + @card_gap)
      bar_max_w = card_w - 20

      if model do
        stats = Map.get(state.model_stats, model, %{count: 0, total_tokens: 0, total_duration: 0})
        model_info = Map.get(state.models, model, %{size_gb: 0})
        size_tag = if model_info.size_gb > 0, do: " #{model_info.size_gb}GB", else: ""
        bar_w = min(bar_max_w, max(2, stats.count * 8))
        family = model_info[:family] || guess_family_short(model)

        acc
        |> Graph.modify(
          {:card_name, idx},
          &text(&1, short_model(model) <> size_tag,
            translate: {panel_x + 22, y + 16},
            fill: @limestone
          )
        )
        |> Graph.modify(
          {:card_detail, idx},
          &text(&1, "#{stats.count} reqs · #{format_number(stats.total_tokens)} tok",
            translate: {panel_x + 22, y + 30}
          )
        )
        |> Graph.modify(
          {:card_bar, idx},
          &rect(&1, {bar_w, 4}, fill: @accent, translate: {panel_x + 22, y + 40})
        )
        |> Graph.modify(
          {:card_status, idx},
          &text(&1, "#{family} · #{stats.total_duration}ms", translate: {panel_x + 22, y + 48})
        )
      else
        acc
        |> Graph.modify(
          {:card_bg, idx},
          &rect(&1, {card_w, @card_h},
            fill: {26, 36, 33, 40},
            stroke: {1, {142, 154, 150, 30}},
            translate: {panel_x + 12, y}
          )
        )
        |> Graph.modify({:card_name, idx}, &text(&1, "", translate: {panel_x + 22, y + 16}))
        |> Graph.modify({:card_detail, idx}, &text(&1, "", translate: {panel_x + 22, y + 30}))
        |> Graph.modify(
          {:card_bar, idx},
          &rect(&1, {1, 4}, fill: @bar_bg, translate: {panel_x + 22, y + 40})
        )
        |> Graph.modify({:card_status, idx}, &text(&1, "", translate: {panel_x + 22, y + 48}))
      end
    end)
  end

  defp modify_log_rows(graph, state, log_x) do
    x = log_x + 12
    top_y = 64
    start_y = top_y + 34

    Enum.reduce(0..(@max_log - 1), graph, fn idx, acc ->
      req = Enum.at(state.request_history, idx)

      if req do
        y = start_y + idx * 16
        age = format_age(System.system_time(:millisecond) - req.timestamp)
        status_color = color_for_status(req.status)

        acc
        |> Graph.modify({:log_time, idx}, &text(&1, age, translate: {x, y}, fill: @text_dim))
        |> Graph.modify(
          {:log_method, idx},
          &text(&1, String.upcase(req.method), translate: {x + 60, y}, fill: @limestone)
        )
        |> Graph.modify(
          {:log_model, idx},
          &text(&1, short_model(req.model), translate: {x + 110, y}, fill: status_color)
        )
        |> Graph.modify(
          {:log_tokens, idx},
          &text(&1, "#{req.tokens_prompt + req.tokens_gen} tok",
            translate: {x + 230, y},
            fill: @accent
          )
        )
        |> Graph.modify(
          {:log_dur, idx},
          &text(&1, "#{req.duration_ms}ms", translate: {x + 300, y}, fill: @text_dim)
        )
      else
        acc
        |> Graph.modify({:log_time, idx}, &text(&1, ""))
        |> Graph.modify({:log_method, idx}, &text(&1, ""))
        |> Graph.modify({:log_model, idx}, &text(&1, ""))
        |> Graph.modify({:log_tokens, idx}, &text(&1, ""))
        |> Graph.modify({:log_dur, idx}, &text(&1, ""))
      end
    end)
  end

  defp modify_token_graph(graph, state, log_x) do
    _panel_w = 0
    bar_base_y = 64 + 250 + 30 + 96

    history = state.request_history |> Enum.take(20) |> Enum.reverse()

    max_tokens =
      max(1, history |> Enum.map(&(&1.tokens_prompt + &1.tokens_gen)) |> Enum.max(fn -> 1 end))

    Enum.reduce(Enum.with_index(history), graph, fn {req, idx}, acc ->
      total = req.tokens_prompt + req.tokens_gen
      h = max(2, trunc(total / max_tokens * 96))
      bar_x = log_x + 16 + idx * 14
      bar_y = bar_base_y - h
      color = color_for_status(req.status)

      acc
      |> Graph.modify(
        {:token_bar, idx},
        &rect(&1, {10, 1}, fill: @bar_bg, translate: {bar_x, bar_base_y - 96})
      )
      |> Graph.modify(
        {:token_fill, idx},
        &rect(&1, {10, h}, fill: color, translate: {bar_x, bar_y})
      )
    end)
  end

  defp modify_status_bar(graph, state, tick, width, height) do
    graph
    |> Graph.modify(:status_bg, &rect(&1, {width, 28}, fill: @status_bg))
    |> Graph.modify(
      :status_text,
      &text(
        &1,
        "FRAME #{tick} │ PROXY 127.0.0.1:11435 → 127.0.0.1:11434 │ MODELS: #{map_size(state.models)} │ [Q] QUIT",
        translate: {10, height - 10},
        fill: @tech_gray
      )
    )
  end

  # ─── Helpers ──────────────────────────────────────────────────────────

  defp color_for_status("ok"), do: @accent
  defp color_for_status("error"), do: @error
  defp color_for_status(_), do: @limestone

  defp short_model(model) do
    model |> String.replace("://", "/") |> String.split("/") |> List.last() |> String.slice(0..18)
  end

  defp guess_family_short(model) do
    m = String.downcase(model)

    cond do
      String.contains?(m, "llama") -> "LLM"
      String.contains?(m, "mistral") -> "MISTRAL"
      String.contains?(m, "mixtral") -> "MOE"
      String.contains?(m, "code") -> "CODE"
      String.contains?(m, "phi") -> "PHI"
      String.contains?(m, "gemma") -> "GEMMA"
      String.contains?(m, "glm") -> "GLM"
      String.contains?(m, "qwen") -> "QWEN"
      String.contains?(m, "deepseek") -> "DS"
      String.contains?(m, "minimax") -> "MM"
      String.contains?(m, "kimi") -> "KIMI"
      String.contains?(m, "llava") -> "VISION"
      true -> "LLM"
    end
  end

  defp format_number(n) when n >= 1_000_000, do: "#{div(n, 1_000_000)}M"
  defp format_number(n) when n >= 1_000, do: "#{div(n, 1_000)}K"
  defp format_number(n), do: "#{n}"

  defp format_age(ms) when ms < 1000, do: "#{ms}ms"
  defp format_age(ms) when ms < 60_000, do: "#{div(ms, 1000)}s"
  defp format_age(ms), do: "#{div(ms, 60_000)}m"

  defp pad_to(list, n), do: list ++ List.duplicate(nil, max(0, n - length(list)))

  defp default_tracker_state,
    do: %{
      total_requests: 0,
      total_tokens: 0,
      total_duration: 0,
      request_history: [],
      model_stats: %{},
      recent_requests_per_sec: 0.0,
      active_connections: 0,
      models: %{}
    }

  defp schedule_anim, do: Process.send_after(self(), :animate, 50)
  defp schedule_tracker_poll, do: Process.send_after(self(), :poll_tracker, 500)
end
