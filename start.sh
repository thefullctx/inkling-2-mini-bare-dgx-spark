#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

BARE_BIN="${BARE_BIN:-bare}"
BARE_MODEL="${BARE_MODEL:-thinkingmachines/Inkling-2-Mini}"
BARE_HOST="${BARE_HOST:-0.0.0.0}"
BARE_PORT="${BARE_PORT:-8080}"
BARE_DRAFTER="${BARE_DRAFTER:-dflash2}"
BARE_DRAFT_STEPS="${BARE_DRAFT_STEPS:-auto}"
BARE_FP8_DENSE="${BARE_FP8_DENSE:-1}"
BARE_BATCH_LANES="${BARE_BATCH_LANES:-1}"
BARE_SSD_CACHE_DIR="${BARE_SSD_CACHE_DIR:-$HOME/.cache/bare/inkling-ssd}"
BARE_SSD_CACHE_GB="${BARE_SSD_CACHE_GB:-32}"

PID_FILE="$ROOT_DIR/bare.pid"
mkdir -p "$ROOT_DIR/logs" "$BARE_SSD_CACHE_DIR"
LOG_FILE="$ROOT_DIR/logs/bare.log"

if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
  echo "BARE is already running (PID $(cat "$PID_FILE")). Use ./status.sh or ./stop.sh."
  exit 0
fi

ARGS=(serve "$BARE_MODEL" --host "$BARE_HOST" --port "$BARE_PORT" --batch-lanes "$BARE_BATCH_LANES")
if [[ -n "$BARE_DRAFTER" ]]; then
  ARGS+=(--drafter "$BARE_DRAFTER" --draft-steps "$BARE_DRAFT_STEPS")
fi
if [[ "$BARE_FP8_DENSE" == "1" ]]; then
  ARGS+=(--fp8-dense)
fi
if [[ -n "${BARE_MAX_MEM_GB:-}" ]]; then
  ARGS+=(--max-mem-gb "$BARE_MAX_MEM_GB")
fi
if [[ -n "$BARE_SSD_CACHE_DIR" ]]; then
  ARGS+=(--ssd-cache-dir "$BARE_SSD_CACHE_DIR" --ssd-cache-gb "$BARE_SSD_CACHE_GB")
fi

if [[ -n "${BARE_CORS_ORIGIN:-}" ]]; then
  ARGS+=(--cors-origin "$BARE_CORS_ORIGIN")
fi

echo "Starting Inkling-2-Mini on BARE ($BARE_HOST:$BARE_PORT)..."
nohup "$BARE_BIN" "${ARGS[@]}" >>"$LOG_FILE" 2>&1 &
PID=$!
echo "$PID" > "$PID_FILE"

for _ in {1..120}; do
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "BARE exited unexpectedly. Last log lines:" >&2
    tail -n 30 "$LOG_FILE" >&2
    rm -f "$PID_FILE"
    exit 1
  fi
  if curl -fsS "http://127.0.0.1:${BARE_PORT}/health" >/dev/null 2>&1; then
    echo "Ready on http://127.0.0.1:${BARE_PORT} (PID $PID)"
    exit 0
  fi
  sleep 0.25
done

echo "Timed out waiting for health check; inspect ./logs.sh" >&2
exit 1
