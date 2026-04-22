#!/bin/bash

OLLAMA="http://127.0.0.1:11434"
PROXY="http://127.0.0.1:11435"

echo "═══════════════════════════════════════════"
echo "  Ollama Vision — Integration Test"
echo "═══════════════════════════════════════════"
echo ""

echo "▸ Fetching models from Ollama (direct)..."
MODELS=$(curl -s "$OLLAMA/api/tags" | python3 -c "import sys,json; [print(m['name']) for m in json.load(sys.stdin).get('models',[])]" 2>/dev/null)

if [ -z "$MODELS" ]; then
  echo "  ✗ No models found. Is Ollama running?"
  exit 1
fi

echo "  ✓ Found models:"
echo "$MODELS" | while read -r m; do echo "    • $m"; done
echo ""

echo "▸ Checking proxy is alive..."
if ! curl -s "$PROXY/api/tags" > /dev/null 2>&1; then
  echo "  ✗ Proxy not responding at $PROXY — start with: SCENIC_LOCAL_TARGET=glfw iex -S mix"
  exit 1
fi
echo "  ✓ Proxy is up"
echo ""

echo "▸ Testing /api/tags through proxy..."
TAGS=$(curl -s "$PROXY/api/tags")
TAG_COUNT=$(echo "$TAGS" | python3 -c "import sys,json; print(len(json.load(sys.stdin).get('models',[])))" 2>/dev/null)
echo "  ✓ Got $TAG_COUNT models via proxy"
echo ""

echo "▸ Testing /api/generate on each model (through proxy)..."
echo "$MODELS" | while read -r model; do
  echo -n "  → $model ... "
  START=$(python3 -c "import time; print(int(time.time()*1000))")
  RESP=$(curl -s "$PROXY/api/generate" \
    -H "Content-Type: application/json" \
    -d "{\"model\":\"$model\",\"prompt\":\"Say hi in 3 words\",\"stream\":false}" \
    --max-time 120 2>/dev/null)
  END=$(python3 -c "import time; print(int(time.time()*1000))")
  WALL_MS=$((END - START))

  STATS=$(echo "$RESP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
prompt_tok = d.get('prompt_eval_count', 0) or 0
gen_tok = d.get('eval_count', 0) or 0
dur_ns = d.get('total_duration', 0) or 0
dur_ms = dur_ns // 1000000 if dur_ns else 0
print(f'{prompt_tok + gen_tok}tok {dur_ms}ms (wall ${WALL_MS}ms)')
" 2>/dev/null)

  TEXT=$(echo "$RESP" | python3 -c "import sys,json; print(json.load(sys.stdin).get('response','')[:50].strip())" 2>/dev/null)

  if [ -n "$TEXT" ]; then
    echo "$TEXT"
    echo "    $STATS"
  else
    echo "    ✗ failed (${WALL_MS}ms wall)"
  fi
done

echo ""
echo "▸ Testing /api/chat on first model (through proxy)..."
FIRST=$(echo "$MODELS" | head -1)
echo -n "  → $FIRST ... "
RESP=$(curl -s "$PROXY/api/chat" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"$FIRST\",\"messages\":[{\"role\":\"user\",\"content\":\"hello\"}],\"stream\":false}" \
  --max-time 120 2>/dev/null)

if echo "$RESP" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('message',{}).get('content','')[:80].strip())" 2>/dev/null; then
  echo "    ✓ chat ok"
else
  echo "    ✗ chat failed"
fi

echo ""
echo "▸ Testing /api/ps through proxy..."
curl -s "$PROXY/api/ps" | python3 -c "import sys,json; d=json.load(sys.stdin); print(f'  Running models: {len(d.get(\"models\",[]))}')" 2>/dev/null || echo "  ✗ ps failed"

echo ""
echo "═══════════════════════════════════════════"
echo "  Done — check the Scenic UI for visuals!"
echo "═══════════════════════════════════════════"