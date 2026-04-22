defmodule Canopy.Proxy do
  use GenServer
  require Logger

  @default_ollama_url "http://127.0.0.1:11434"
  @default_proxy_port 11435

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def init(opts) do
    ollama_url = Keyword.get(opts, :ollama_url, System.get_env("OLLAMA_URL", @default_ollama_url))

    proxy_port =
      Keyword.get(
        opts,
        :proxy_port,
        System.get_env("OLLAMA_PROXY_PORT", "#{@default_proxy_port}") |> String.to_integer()
      )

    dispatch =
      :cowboy_router.compile([
        {:_,
         [
           {"/api/generate", Canopy.Proxy.GenerateHandler, [ollama_url: ollama_url]},
           {"/api/chat", Canopy.Proxy.ChatHandler, [ollama_url: ollama_url]},
           {"/api/embeddings", Canopy.Proxy.PassthroughHandler, [ollama_url: ollama_url]},
           {"/api/tags", Canopy.Proxy.PassthroughHandler, [ollama_url: ollama_url]},
           {"/api/show", Canopy.Proxy.PassthroughHandler, [ollama_url: ollama_url]},
           {"/api/ps", Canopy.Proxy.PassthroughHandler, [ollama_url: ollama_url]},
           {:_, Canopy.Proxy.PassthroughHandler, [ollama_url: ollama_url]}
         ]}
      ])

    case :cowboy.start_clear(:canopy_proxy, [port: proxy_port], %{env: %{dispatch: dispatch}}) do
      {:ok, _} ->
        Logger.info("Canopy proxy listening on port #{proxy_port}, forwarding to #{ollama_url}")

        {:ok, %{ollama_url: ollama_url, proxy_port: proxy_port}}

      {:error, {:shutdown, {_, _, reason}}} ->
        Logger.warning(
          "Could not start proxy on port #{proxy_port}: #{inspect(reason)}. Running in monitor-only mode."
        )

        {:ok, %{ollama_url: ollama_url, proxy_port: nil}}

      {:error, reason} ->
        Logger.warning("Could not start proxy: #{inspect(reason)}. Running in monitor-only mode.")
        {:ok, %{ollama_url: ollama_url, proxy_port: nil}}
    end
  end
end

defmodule Canopy.Proxy.PassthroughHandler do
  require Logger

  def init(req, opts) do
    ollama_url = Keyword.get(opts, :ollama_url)
    path = :cowboy_req.path(req) |> to_string()
    method = :cowboy_req.method(req) |> to_string() |> String.downcase()
    {:ok, body, req} = :cowboy_req.read_body(req, %{length: 10_000_000, timeout: 60_000})

    Canopy.Tracker.track_request(%{
      "method" => method,
      "path" => path,
      "status" => "ok"
    })

    target_url = ollama_url <> path

    req_opts = [
      headers: [{"content-type", "application/json"}],
      receive_timeout: 300_000,
      decode_body: false
    ]

    req_opts = if body != "", do: Keyword.put(req_opts, :body, body), else: req_opts

    resp =
      case method do
        "get" -> Req.get(target_url, req_opts)
        "post" -> Req.post(target_url, req_opts)
        "put" -> Req.put(target_url, req_opts)
        "delete" -> Req.delete(target_url, req_opts)
        _ -> Req.post(target_url, req_opts)
      end

    case resp do
      {:ok, %Req.Response{status: status, body: resp_body}} ->
        resp_binary = if is_binary(resp_body), do: resp_body, else: Jason.encode!(resp_body)

        {:ok,
         :cowboy_req.reply(status, %{"content-type" => "application/json"}, resp_binary, req),
         opts}

      {:error, reason} ->
        Logger.warning("Passthrough proxy error for #{path}: #{inspect(reason)}")

        {:ok,
         :cowboy_req.reply(
           502,
           %{"content-type" => "application/json"},
           ~s({"error":"proxy error"}),
           req
         ), opts}
    end
  rescue
    e ->
      Logger.warning("Passthrough handler error: #{inspect(e)}\n#{__STACKTRACE__}")

      {:ok,
       :cowboy_req.reply(
         500,
         %{"content-type" => "application/json"},
         ~s({"error":"internal error"}),
         req
       ), opts}
  end
end

defmodule Canopy.Proxy.GenerateHandler do
  require Logger

  def init(req, opts) do
    ollama_url = Keyword.get(opts, :ollama_url)
    {:ok, body, req} = :cowboy_req.read_body(req, %{length: 10_000_000, timeout: 60_000})

    parsed =
      case Jason.decode(body) do
        {:ok, p} ->
          Map.merge(p, %{"method" => "post", "path" => "/api/generate", "status" => "ok"})

        _ ->
          %{"method" => "post", "path" => "/api/generate", "status" => "ok"}
      end

    target_url = ollama_url <> "/api/generate"

    case Req.post(target_url,
           body: body,
           headers: [{"content-type", "application/json"}],
           receive_timeout: 300_000,
           decode_body: false
         ) do
      {:ok, %Req.Response{status: status, body: resp_body}} ->
        resp_binary = if is_binary(resp_body), do: resp_body, else: Jason.encode!(resp_body)

        metrics = parse_generate_metrics(resp_binary)
        tracked = Map.merge(parsed, metrics)
        Canopy.Tracker.track_request(tracked)

        {:ok,
         :cowboy_req.reply(status, %{"content-type" => "application/json"}, resp_binary, req),
         opts}

      {:error, reason} ->
        Logger.warning("/api/generate proxy error: #{inspect(reason)}")
        Canopy.Tracker.track_request(Map.put(parsed, "status", "error"))

        {:ok,
         :cowboy_req.reply(
           502,
           %{"content-type" => "application/json"},
           ~s({"error":"proxy error"}),
           req
         ), opts}
    end
  rescue
    e ->
      Logger.warning("/api/generate handler error: #{inspect(e)}\n#{__STACKTRACE__}")

      {:ok,
       :cowboy_req.reply(
         500,
         %{"content-type" => "application/json"},
         ~s({"error":"internal error"}),
         req
       ), opts}
  end

  defp parse_generate_metrics(resp_binary) when is_binary(resp_binary) do
    lines = String.split(resp_binary, "\n", trim: true)

    lines
    |> Enum.reduce(%{}, fn line, acc ->
      case Jason.decode(line) do
        {:ok, json} ->
          acc
          |> maybe_put("prompt_eval_count", json["prompt_eval_count"], acc)
          |> maybe_put("eval_count", json["eval_count"], acc)
          |> maybe_put("total_duration", json["total_duration"], acc)
          |> maybe_put("model", json["model"], acc)

        _ ->
          acc
      end
    end)
  end

  defp parse_generate_metrics(_), do: %{}

  defp maybe_put(acc, key, value, _existing) when not is_nil(value) do
    Map.put(acc, key, value)
  end

  defp maybe_put(acc, _key, _value, _existing), do: acc
end

defmodule Canopy.Proxy.ChatHandler do
  require Logger

  def init(req, opts) do
    ollama_url = Keyword.get(opts, :ollama_url)
    {:ok, body, req} = :cowboy_req.read_body(req, %{length: 10_000_000, timeout: 60_000})

    parsed =
      case Jason.decode(body) do
        {:ok, p} -> Map.merge(p, %{"method" => "post", "path" => "/api/chat", "status" => "ok"})
        _ -> %{"method" => "post", "path" => "/api/chat", "status" => "ok"}
      end

    target_url = ollama_url <> "/api/chat"

    case Req.post(target_url,
           body: body,
           headers: [{"content-type", "application/json"}],
           receive_timeout: 300_000,
           decode_body: false
         ) do
      {:ok, %Req.Response{status: status, body: resp_body}} ->
        resp_binary = if is_binary(resp_body), do: resp_body, else: Jason.encode!(resp_body)

        metrics = parse_chat_metrics(resp_binary)
        tracked = Map.merge(parsed, metrics)
        Canopy.Tracker.track_request(tracked)

        {:ok,
         :cowboy_req.reply(status, %{"content-type" => "application/json"}, resp_binary, req),
         opts}

      {:error, reason} ->
        Logger.warning("/api/chat proxy error: #{inspect(reason)}")
        Canopy.Tracker.track_request(Map.put(parsed, "status", "error"))

        {:ok,
         :cowboy_req.reply(
           502,
           %{"content-type" => "application/json"},
           ~s({"error":"proxy error"}),
           req
         ), opts}
    end
  rescue
    e ->
      Logger.warning("/api/chat handler error: #{inspect(e)}\n#{__STACKTRACE__}")

      {:ok,
       :cowboy_req.reply(
         500,
         %{"content-type" => "application/json"},
         ~s({"error":"internal error"}),
         req
       ), opts}
  end

  defp parse_chat_metrics(resp_binary) when is_binary(resp_binary) do
    lines = String.split(resp_binary, "\n", trim: true)

    lines
    |> Enum.reduce(%{}, fn line, acc ->
      case Jason.decode(line) do
        {:ok, json} ->
          acc
          |> maybe_put("prompt_eval_count", json["prompt_eval_count"])
          |> maybe_put("eval_count", json["eval_count"])
          |> maybe_put("total_duration", json["total_duration"])
          |> maybe_put("model", json["model"])

        _ ->
          acc
      end
    end)
  end

  defp parse_chat_metrics(_), do: %{}

  defp maybe_put(acc, _key, nil), do: acc
  defp maybe_put(acc, key, value), do: Map.put(acc, key, value)
end
