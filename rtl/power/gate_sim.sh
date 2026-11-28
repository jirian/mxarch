#!/usr/bin/env bash
# Replay the real Qwen3 operand vectors through routed netlists and record VCDs.
# Usage (from rtl/): power/gate_sim.sh <wrapper> [<wrapper> ...]
# Needs power/netlists/<wrapper>.v (6_final.v of the 2.5 ns ORFS run) and Verilator.
# Dot-product wrappers only; operand transformers need +define+OPERAND_B runs too.
set -euo pipefail
for d in "$@"; do
  b=build/power/$d
  verilator --binary --trace -Wno-fatal --top-module tb_power -Mdir "$b" -DDUT_"$d" \
    power/cells_sim.v power/netlists/"$d".v rtl/mx9_units.sv rtl/mx9_units_sm.sv \
    power/tb_power.sv -o tb > "$b.log" 2>&1 || { echo "$d: build failed, see $b.log"; exit 1; }
  "$b"/tb +vcd=power/"$d".vcd | grep -E "vectors|PASS|FAIL" | sed "s/^/$d: /"
done
