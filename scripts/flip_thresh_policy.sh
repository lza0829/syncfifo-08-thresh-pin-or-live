#!/bin/sh
# 权威翻面：把当前策略写入 harness/policies/ACTIVE，并立即用该档重走
# 改阈轨迹。不带参数时回显当前 ACTIVE。
#
# usage:
#   scripts/flip_thresh_policy.sh live   # 翻到直播（默认权威）
#   scripts/flip_thresh_policy.sh pin    # 翻到钉锁
#   scripts/flip_thresh_policy.sh         # 查看当前标记
set -e

ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
MARKER="$ROOT/harness/policies/ACTIVE"

if [ $# -eq 0 ]; then
    if [ -f "$MARKER" ]; then
        echo "ACTIVE=$(tr -d '[:space:]' < "$MARKER")"
    else
        echo "ACTIVE=live (default; 无 ACTIVE 标记)"
    fi
    exit 0
fi

POLICY="$1"
case "$POLICY" in
    live|pin)
        printf '%s\n' "$POLICY" > "$MARKER"
        chmod 0644 "$MARKER" 2>/dev/null || true
        echo "THRESH_AUTHORITY_FLIPPED policy=$POLICY marker=$MARKER"
        exec sh "$ROOT/scripts/run_thresh.sh" "$POLICY"
        ;;
    *)
        echo "flip_thresh_policy: unknown policy '$POLICY' (want live|pin)" >&2
        exit 2
        ;;
esac
