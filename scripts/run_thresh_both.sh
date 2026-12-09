#!/bin/sh
# 权威翻面重走：同一条改阈轨迹分别用 live（直播）与 pin（钉锁）各跑一遍，
# 再由 harness.thresh_gate 核对中段灯态整段对调、乙队列不串动、改回不抖、
# 改沿有标记、VCD 含沿信号。
#
# 产物：
#   data/runs/thresh_live.log / .vcd
#   data/runs/thresh_pin.log  / .vcd
#   data/runs/thresh_swap.log  双档对调裁决报告
set -e

ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"

sh "$ROOT/scripts/run_thresh.sh" live
sh "$ROOT/scripts/run_thresh.sh" pin

# POSIX sh has no pipefail; gate on the report's final verdict line instead
# of the pipeline status (tee would mask the python exit code).
python3 -m harness.thresh_gate --verify 2>&1 | tee "$OUT/thresh_swap.log"
grep -q "总评：通过" "$OUT/thresh_swap.log"

echo "THRESH_AUTHORITY_SWAP_PASS" | tee -a "$OUT/thresh_swap.log"
