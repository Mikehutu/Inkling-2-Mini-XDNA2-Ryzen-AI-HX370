#!/usr/bin/env bash
# Start the Inkling-2-Mini OpenAI-compatible server (TriHelix v2.2).
# Zero-config: env vars override defaults; auto-discovers ./bin & ./models.
# Usage: ./start.sh [--fg] | PORT=8080 DFLASH=1 ./start.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${REPO_ROOT}/.serve.log"
PID_FILE="${REPO_ROOT}/.serve.pid"

FG_MODE=0
[[ "${1:-}" == "--fg" ]] && FG_MODE=1

HOST="${HOST:-${ZIG_XDNA_HOST:-0.0.0.0}}"
PORT="${PORT:-${ZIG_XDNA_PORT:-8080}}"
MODEL_DIR="${MODEL_DIR:-${REPO_ROOT}/models/inkling-2-mini}"
DFLASH="${DFLASH:-1}"
THREADS="${THREADS:-${TRIHELIX_THREADS:-8}}"
export TRIHELIX_THREADS="$THREADS"
export WSLENV="TRIHELIX_THREADS:TRIHELIX_DFLASH_MAX_W${WSLENV:+:$WSLENV}"
NPU_DIR="${ZIG_XDNA_UNIV_B4_DIR:-cpu}"

to_win() {
    local p="$1"
    if [[ "$p" =~ ^[A-Za-z]:\\ || "$p" == "none" || "$p" == "cpu" ]]; then
        echo "$p"
    else
        wslpath -w "$p"
    fi
}

if [[ -z "${TRIHELIX_BIN:-}" ]]; then
    for cand in "${REPO_ROOT}/bin/trihelix.exe" "${REPO_ROOT}/../trihelix/zig-out/bin/trihelix.exe" "$(command -v trihelix.exe 2>/dev/null || true)"; do
        [[ -n "$cand" && -f "$cand" ]] && { TRIHELIX_BIN="$cand"; break; }
    done
fi
if [[ -z "${TRIHELIX_BIN:-}" ]]; then
    echo "ERROR: trihelix.exe not found. Set TRIHELIX_BIN or place trihelix.exe in ./bin/." >&2
    exit 1
fi

MODEL_XDNA="${INKLING2_MODEL:-${MODEL_DIR}/Inkling-2-Mini-v2.xdna}"
if [[ ! -f "$MODEL_XDNA" ]]; then
    echo "ERROR: Inkling-2-Mini-v2.xdna not found at ${MODEL_XDNA}" >&2
    exit 1
fi

DFLASH_ARG="none"
if [[ "$DFLASH" == "1" && -f "${MODEL_DIR}/Inkling-2-Mini-DFlash2.xdna" ]]; then
    DFLASH_ARG="$(to_win "${MODEL_DIR}/Inkling-2-Mini-DFlash2.xdna")"
fi

MODEL_WIN="$(to_win "$MODEL_XDNA")"
NPU_WIN="$(to_win "$NPU_DIR")"

if [[ "$FG_MODE" == "1" ]]; then
    exec "$TRIHELIX_BIN" serve-inkling2 "$NPU_WIN" "$MODEL_WIN" "$DFLASH_ARG" "$PORT" "$HOST" < /dev/null
fi

rm -f "$LOG_FILE" "$PID_FILE"
nohup "$TRIHELIX_BIN" serve-inkling2 "$NPU_WIN" "$MODEL_WIN" "$DFLASH_ARG" "$PORT" "$HOST" < /dev/null > "$LOG_FILE" 2>&1 &
SRV_PID=$!
echo "$SRV_PID" > "$PID_FILE"

WIN_HOST="$(ip route show default | awk '{print $3; exit}')"
for _ in $(seq 1 30); do
    for candidate in "127.0.0.1" "$WIN_HOST"; do
        [[ -z "$candidate" ]] && continue
        if curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null; then
            echo ""
            echo "[recipe] Inkling-2-Mini OpenAI server ready at http://${candidate}:${PORT} (PID ${SRV_PID})"
            exit 0
        fi
    done
    sleep 0.5
done

echo "ERROR: Server failed to become healthy on port ${PORT}. Check ${LOG_FILE}" >&2
exit 1
