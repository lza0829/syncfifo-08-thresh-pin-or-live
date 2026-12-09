#!/bin/sh
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"

RTL_FILES="rtl/fifo_mem.v rtl/fifo_ptr.v rtl/fifo_flags.v rtl/sync_fifo.v"

check_no_latch() {
    log="$1"
    # Single quotes: keep '$dlatch' literal so the shell does not expand $d.
    if grep -E '\$_DLATCH|\$dlatch' "$log" >/dev/null 2>&1; then
        echo "SYNTH_FAIL latch_markers_present log=$log"
        grep -nE '\$_DLATCH|\$dlatch' "$log" | head -20
        return 1
    fi
    # Positive latch wording without an explicit zero-latch excuse.
    if grep -Ei 'inferred latch|latches were inferred' "$log" >/dev/null 2>&1; then
        echo "SYNTH_FAIL inferred_latch_wording log=$log"
        return 1
    fi
    return 0
}

# 1) Default authority: thresh_live (AF_PIN_LOCK=0). This is the log the
#    harness 综合体检 view parses.
yosys -Q -p "
  read_verilog -I rtl $RTL_FILES
  hierarchy -check -top sync_fifo
  proc; opt; fsm; opt; memory; opt
  check -assert
  stat
" 2>&1 | tee "$OUT/synth.log"
check_no_latch "$OUT/synth.log" || { echo "SYNTH_FAIL live_config" | tee -a "$OUT/synth.log"; exit 1; }
echo "SYNTH_PASS no_latch_markers policy=live" | tee -a "$OUT/synth.log"

# 2) Pin authority: re-elaborate the top with AF_PIN_LOCK=1 (the reset-captured
#    threshold register is now the lamp authority). Must also be latch-free.
yosys -Q -p "
  read_verilog -I rtl $RTL_FILES
  chparam -set AF_PIN_LOCK 1 sync_fifo
  hierarchy -check -top sync_fifo
  proc; opt; fsm; opt; memory; opt
  check -assert
  stat
" 2>&1 | tee "$OUT/synth_pin.log"
check_no_latch "$OUT/synth_pin.log" || { echo "SYNTH_FAIL pin_config" | tee -a "$OUT/synth_pin.log"; exit 1; }
grep -q "AF_PIN_LOCK" "$OUT/synth_pin.log" 2>/dev/null || true
echo "SYNTH_PIN_PASS no_latch_markers policy=pin" | tee -a "$OUT/synth_pin.log"
