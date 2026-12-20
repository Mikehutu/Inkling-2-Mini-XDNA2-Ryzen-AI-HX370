#!/usr/bin/env bash
# Start the Inkling-2-Mini OpenAI-compatible server (TriHelix v1.0.5).
# Supports both native Linux x86_64 (`trihelix`) and WSL2 (`trihelix.exe`).
# Zero-config: env vars override optional recipe.conf; auto-downloads TriHelix
# and missing .xdna weights from Hugging Face (no Python required).
# Usage: ./start.sh [--fg] | PORT=8080 DFLASH=1 ./start.sh
set -euo pipefail

IS_WSL=0
if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null && command -v wslpath >/dev/null 2>&1; then
    IS_WSL=1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${REPO_ROOT}/recipe.conf"
LOG_FILE="${REPO_ROOT}/.serve.log"
PID_FILE="${REPO_ROOT}/.serve.pid"

FG_MODE=0
[[ "${1:-}" == "--fg" ]] && FG_MODE=1

_ENV_HOST="${HOST:-${TRIHELIX_HOST:-${ZIG_XDNA_HOST:-}}}"
_ENV_PORT="${PORT:-${TRIHELIX_PORT:-${ZIG_XDNA_PORT:-}}}"
_ENV_MODEL_DIR="${MODEL_DIR:-}"
_ENV_HF_REPO="${HF_REPO:-}"
_ENV_AUTO_DL="${AUTO_DOWNLOAD:-}"
_ENV_DFLASH="${DFLASH:-}"
_ENV_THREADS="${THREADS:-${TRIHELIX_THREADS:-}}"
_ENV_BIN="${TRIHELIX_BIN:-}"

if [[ -f "$CONF_FILE" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        key="${line%%=*}"
        val="${line#*=}"
        key="$(echo "$key" | xargs)"
        val="${val#\"}" ; val="${val%\"}"
        val="${val#\'}" ; val="${val%\'}"
        [[ -n "$key" ]] && export "${key}=${val}"
    done < "$CONF_FILE"
fi

[[ -n "$_ENV_HOST" ]] && HOST="$_ENV_HOST"
[[ -n "$_ENV_PORT" ]] && PORT="$_ENV_PORT"
[[ -n "$_ENV_MODEL_DIR" ]] && MODEL_DIR="$_ENV_MODEL_DIR"
[[ -n "$_ENV_HF_REPO" ]] && HF_REPO="$_ENV_HF_REPO"
[[ -n "$_ENV_AUTO_DL" ]] && AUTO_DOWNLOAD="$_ENV_AUTO_DL"
[[ -n "$_ENV_DFLASH" ]] && DFLASH="$_ENV_DFLASH"
[[ -n "$_ENV_THREADS" ]] && TRIHELIX_THREADS="$_ENV_THREADS"
[[ -n "$_ENV_BIN" ]] && TRIHELIX_BIN="$_ENV_BIN"

HOST="${HOST:-0.0.0.0}"
PORT="${PORT:-8080}"
MODEL_DIR="${MODEL_DIR:-${REPO_ROOT}/models/inkling-2-mini}"
HF_REPO="${HF_REPO:-hutubros-lab/Inkling-2-Mini-XDNA2}"
AUTO_DOWNLOAD="${AUTO_DOWNLOAD:-1}"
if [[ "$IS_WSL" == "1" ]]; then
    TRIHELIX_RELEASE_URL="${TRIHELIX_RELEASE_URL:-https://github.com/Mikehutu/trihelix/releases/download/v1.0.5/trihelix-win-x64.zip}"
else
    TRIHELIX_RELEASE_URL="${TRIHELIX_RELEASE_URL:-https://github.com/Mikehutu/trihelix/releases/download/v1.0.5/trihelix-linux-x64.tar.gz}"
fi
DFLASH="${DFLASH:-1}"
export TRIHELIX_THREADS="${TRIHELIX_THREADS:-8}"
export WSLENV="TRIHELIX_KV_QUANT:TRIHELIX_SPIN_ITERS:TRIHELIX_THREADS:TRIHELIX_DFLASH_MAX_W${WSLENV:+:$WSLENV}"
NPU_DIR="${TRIHELIX_UNIV_B4_DIR:-${ZIG_XDNA_UNIV_B4_DIR:-cpu}}"

if [[ "$IS_WSL" == "1" && -d "/mnt/c/Windows/System32" && ! -f "/mnt/c/Windows/System32/vcruntime140_1.dll" ]]; then
    echo "[recipe] WARNING: Missing C:\\Windows\\System32\\vcruntime140_1.dll (required by hrx.dll)." >&2
    echo "[recipe] Install with: powershell.exe -Command \"winget install -e --id Microsoft.VCRedist.2015+.x64\"" >&2
fi

WIN_HOST=""
if [[ "$IS_WSL" == "1" ]]; then
    WIN_HOST="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
fi
for candidate in "127.0.0.1" "$WIN_HOST"; do
    [[ -z "$candidate" ]] && continue
    if HEALTH="$(curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"trihelix"'* || "$HEALTH" == *'"zig-xdna"'* ]]; then
        echo "[recipe] Already running at http://${candidate}:${PORT} -> ${HEALTH}"
        exit 0
    fi
done

to_win() {
    local p="$1"
    if [[ "$IS_WSL" != "1" || "$p" == "none" || "$p" == "cpu" ]]; then
        echo "$p"
    elif [[ "$p" =~ ^[A-Za-z]:\\ ]]; then
        echo "$p"
    else
        wslpath -w "$p"
    fi
}

if [[ -z "${TRIHELIX_BIN:-}" ]]; then
    if [[ "$IS_WSL" == "1" ]]; then
        for cand in "${REPO_ROOT}/bin/trihelix.exe" "${TRIHELIX_HOME:-}/bin/trihelix.exe" "$(command -v trihelix.exe 2>/dev/null || true)"; do
            [[ -n "$cand" && -f "$cand" ]] && { TRIHELIX_BIN="$cand"; break; }
        done
    else
        for cand in "${REPO_ROOT}/bin/trihelix" "${TRIHELIX_HOME:-}/bin/trihelix" "$(command -v trihelix 2>/dev/null || true)"; do
            [[ -n "$cand" && -x "$cand" ]] && { TRIHELIX_BIN="$cand"; break; }
        done
    fi
fi
if [[ -z "${TRIHELIX_BIN:-}" && "$AUTO_DOWNLOAD" == "1" ]]; then
    echo "[recipe] Downloading TriHelix v1.0.5 runtime from ${TRIHELIX_RELEASE_URL}..."
    mkdir -p "${REPO_ROOT}/bin" "${REPO_ROOT}/kernels"
    if [[ "$IS_WSL" == "1" ]]; then
        TMP_ZIP="/tmp/trihelix-bundle-$$.zip"
        if [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
            curl -fL --progress-bar -H "Authorization: Bearer ${GH_TOKEN:-${GITHUB_TOKEN}}" "$TRIHELIX_RELEASE_URL" -o "$TMP_ZIP"
        else
            curl -fL --progress-bar "$TRIHELIX_RELEASE_URL" -o "$TMP_ZIP"
        fi
        if command -v unzip >/dev/null 2>&1; then
            unzip -qo "$TMP_ZIP" -d "${REPO_ROOT}"
        else
            python3 -m zipfile -e "$TMP_ZIP" "${REPO_ROOT}"
        fi
        rm -f "$TMP_ZIP"
        [[ -f "${REPO_ROOT}/bin/trihelix.exe" ]] && TRIHELIX_BIN="${REPO_ROOT}/bin/trihelix.exe"
    else
        TMP_TGZ="/tmp/trihelix-bundle-$$.tar.gz"
        if [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
            curl -fL --progress-bar -H "Authorization: Bearer ${GH_TOKEN:-${GITHUB_TOKEN}}" "$TRIHELIX_RELEASE_URL" -o "$TMP_TGZ"
        else
            curl -fL --progress-bar "$TRIHELIX_RELEASE_URL" -o "$TMP_TGZ"
        fi
        tar -xzf "$TMP_TGZ" -C "${REPO_ROOT}"
        rm -f "$TMP_TGZ"
        [[ -x "${REPO_ROOT}/bin/trihelix" ]] && TRIHELIX_BIN="${REPO_ROOT}/bin/trihelix"
    fi
fi
if [[ -z "${TRIHELIX_BIN:-}" ]]; then
    echo "ERROR: TriHelix binary not found. Set TRIHELIX_BIN or re-run with AUTO_DOWNLOAD=1." >&2
    exit 1
fi
if [[ "$IS_WSL" != "1" && -z "${HRX_LIB:-}" && -f "${REPO_ROOT}/lib/libhrx.so" ]]; then
    export HRX_LIB="${REPO_ROOT}/lib/libhrx.so"
fi

hf_fetch() {
    local fname="$1"
    local dest="${MODEL_DIR}/${fname}"
    local part="${dest}.part"
    local url="https://huggingface.co/${HF_REPO}/resolve/main/${fname}"
    mkdir -p "$MODEL_DIR"
    echo "[recipe] Downloading ${fname} from ${HF_REPO} -> ${MODEL_DIR}..."
    if command -v hf >/dev/null 2>&1; then
        hf download "$HF_REPO" "$fname" --local-dir "$MODEL_DIR" && [[ -f "$dest" ]] && return 0
    elif command -v huggingface-cli >/dev/null 2>&1; then
        huggingface-cli download "$HF_REPO" "$fname" --local-dir "$MODEL_DIR" && [[ -f "$dest" ]] && return 0
    elif python3 -c "import huggingface_hub" >/dev/null 2>&1; then
        python3 - "$HF_REPO" "$fname" "$MODEL_DIR" <<'PY' && [[ -f "$dest" ]] && return 0
import sys
from huggingface_hub import hf_hub_download
hf_hub_download(repo_id=sys.argv[1], filename=sys.argv[2], local_dir=sys.argv[3])
PY
    fi
    if [[ -n "${HF_TOKEN:-}" ]]; then
        curl -fL -C - --progress-bar -H "Authorization: Bearer ${HF_TOKEN}" "$url" -o "$part"
    else
        curl -fL -C - --progress-bar "$url" -o "$part"
    fi
    mv -f "$part" "$dest"
}

MODEL_XDNA="${INKLING2_MODEL:-${MODEL_DIR}/Inkling-2-Mini-v2.xdna}"
if [[ ! -f "$MODEL_XDNA" ]]; then
    if [[ "$AUTO_DOWNLOAD" == "1" ]]; then
        hf_fetch "Inkling-2-Mini-v2.xdna"
    else
        echo "ERROR: Inkling-2-Mini-v2.xdna not found at ${MODEL_XDNA}" >&2
        exit 1
    fi
fi

DFLASH_ARG="none"
if [[ "$DFLASH" == "1" ]]; then
    DFLASH_FILE="${MODEL_DIR}/Inkling-2-Mini-DFlash2.xdna"
    if [[ ! -f "$DFLASH_FILE" && "$AUTO_DOWNLOAD" == "1" ]]; then
        hf_fetch "Inkling-2-Mini-DFlash2.xdna"
    fi
    [[ -f "$DFLASH_FILE" ]] && DFLASH_ARG="$(to_win "$DFLASH_FILE")"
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

for _ in $(seq 1 45); do
    for candidate in "127.0.0.1" "$WIN_HOST"; do
        [[ -z "$candidate" ]] && continue
        if HEALTH="$(curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"trihelix"'* || "$HEALTH" == *'"zig-xdna"'* ]]; then
            echo ""
            echo "[recipe] READY at http://${candidate}:${PORT}/v1 -> ${HEALTH}"
            echo "[recipe] Stop anytime with: ./stop.sh"
            exit 0
        fi
    done
    sleep 1
done

echo "ERROR: Server failed to become healthy on port ${PORT}. Check ${LOG_FILE}" >&2
exit 1
