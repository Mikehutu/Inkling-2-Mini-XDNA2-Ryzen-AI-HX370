#!/usr/bin/env bash
set -euo pipefail

PORT="${PORT:-8080}"
WIN_HOST=""
if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    WIN_HOST="$(ip route show default 2>/dev/null | awk '{print $3; exit}' || true)"
fi

for candidate in "127.0.0.1" "$WIN_HOST"; do
    [[ -z "$candidate" ]] && continue
    if HEALTH="$(curl -fsS -m 2 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"trihelix"'* || "$HEALTH" == *'"zig-xdna"'* ]]; then
        echo "[recipe] HEALTHY at http://${candidate}:${PORT}/v1"
        echo "  /health    : ${HEALTH}"
        MODELS="$(curl -fsS -m 2 "http://${candidate}:${PORT}/v1/models" 2>/dev/null || true)"
        [[ -n "$MODELS" ]] && echo "  /v1/models : ${MODELS}"
        exit 0
    fi
done

echo "[recipe] NOT running on port ${PORT}"
exit 1
