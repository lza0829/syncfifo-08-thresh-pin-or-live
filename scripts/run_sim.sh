#!/bin/sh
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"

RTL="rtl/fifo_mem.v rtl/fifo_ptr.v rtl/fifo_flags.v rtl/sync_fifo.v"

iverilog -g2012 -I rtl -o "$OUT/tb_sync_fifo.vvp" \
  $RTL tb/tb_sync_fifo.v
vvp "$OUT/tb_sync_fifo.vvp" | tee "$OUT/sim.log"
grep -q "TB_PASS" "$OUT/sim.log"

iverilog -g2012 -I rtl -o "$OUT/tb_level_marks.vvp" \
  $RTL tb/tb_level_marks.v
vvp "$OUT/tb_level_marks.vvp" | tee "$OUT/marks.log"
grep -q "MARKS_PASS" "$OUT/marks.log"

echo "SIM_SUITE_PASS" | tee -a "$OUT/sim.log"

# Runtime almost-full side-port authority trajectory: run the same
# 12->14 / park-at-13 trace under BOTH live and pin policies and gate the
# complementary middle segment, queue-B isolation and edge marks.
sh "$ROOT/scripts/run_thresh_both.sh"
echo "THRESH_TRAJECTORY_PASS live+pin swap" | tee -a "$OUT/sim.log"
