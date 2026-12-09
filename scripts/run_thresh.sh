#!/bin/sh
# Run the runtime almost-full side-port trajectory under ONE authority.
#
# usage:
#   scripts/run_thresh.sh [live|pin]
#
# Resolution order for the policy:
#   1) first positional argument
#   2) THRESH_POLICY environment variable
#   3) harness/policies/ACTIVE marker file (written by flip_thresh_policy.sh)
#   4) default: live（直播）
#
# Outputs:
#   data/runs/thresh_<policy>.log   逐拍 THRESH_SAMPLE / THRESH_EDGE 记录
#   data/runs/thresh_<policy>.vcd  波形（含 af_thresh / af_edge 改沿）
#   data/runs/tb_thresh_<policy>.vvp
set -e

ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"

POLICY="${1:-${THRESH_POLICY:-}}"
if [ -z "$POLICY" ] && [ -f "$ROOT/harness/policies/ACTIVE" ]; then
    POLICY="$(tr -d '[:space:]' < "$ROOT/harness/policies/ACTIVE")"
fi
POLICY="${POLICY:-live}"

case "$POLICY" in
    live)
        MACRO=""
        ;;
    pin)
        MACRO="-DTHRESH_POLICY_PIN"
        ;;
    *)
        echo "run_thresh: unknown policy '$POLICY' (want live|pin)" >&2
        exit 2
        ;;
esac

RTL="rtl/fifo_mem.v rtl/fifo_ptr.v rtl/fifo_flags.v rtl/sync_fifo.v"
LOG="$OUT/thresh_${POLICY}.log"
VCD="$OUT/thresh_${POLICY}.vcd"
VVP="$OUT/tb_thresh_${POLICY}.vvp"

# shellcheck disable=SC2086
iverilog -g2012 -I rtl $MACRO -o "$VVP" $RTL tb/tb_thresh_switch.v
vvp "$VVP" "+vcd=$VCD" 2>&1 | tee "$LOG"

if ! grep -q "THRESH_POLICY_PASS policy=${POLICY}" "$LOG"; then
    echo "THRESH_RUN_FAIL policy=${POLICY}" | tee -a "$LOG"
    exit 1
fi
echo "THRESH_RUN_PASS policy=${POLICY} log=${LOG} vcd=${VCD}" | tee -a "$LOG"
