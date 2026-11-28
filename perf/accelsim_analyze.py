#!/usr/bin/env python3
"""Accel-Sim validation and hardware-scaling prediction for the mxgemm5 kernels.

Usage: accelsim_analyze.py [--launch-cycles N] <sim run dir> <timing.txt> [more sim run dirs...]

--launch-cycles N subtracts N cycles per kernel (SM90_H100 models a 5000-cycle launch
latency, 2.5 us; measured times come from back-to-back launches that hide most of it).

Reads gpu_tot_sim_cycle from each <name>.log (names as in accelsim_runs_*.txt:
<shape>-m<mode>-{stock,cal}, <shape>-spt1, <shape>-ag2) and the cold-L2 median
times from mxgemm5's timing.txt, then prints
  1. per kernel: simulated vs measured time,
  2. the validation gate: simulated vs measured time relative to INT8 (|error| <= 15%),
  3. predictions for hardware-scaled MX9: Avant-Garde (+2 cycles) and late shift /
     SPT (+0, +1 cycle) on the INT8-k16 instruction stream, with MX9's extra operand
     bytes charged against the measured bandwidth.
"""
import re
import sys
from pathlib import Path

CLOCK_HZ = 1.98e9                  # SM clock, constant during the timing run
MODES = {0: "INT8", 1: "MXINT8", 2: "MX9", 3: "INT8K16"}
SHAPES = {"qkv16": ("qkv", 16, 6144, 4096), "o128": ("o", 128, 4096, 4096), "o1024": ("o", 1024, 4096, 4096)}
GATE = 0.15


def sim_cycles(dirs):
    cycles = {}
    for d in dirs:
        for log in Path(d).glob("*.log"):
            hits = re.findall(r"^gpu_tot_sim_cycle\s*=\s*(\d+)", log.read_text(errors="replace"), re.M)
            if hits:
                cycles[log.stem] = int(hits[-1])
    return cycles


def measured(timing):
    t, bw = {}, None
    for line in Path(timing).read_text().splitlines():
        m = re.search(r"streaming-read bandwidth (\d+) GB/s", line)
        if m:
            bw = float(m.group(1)) * 1e9
        f = line.split()
        if len(f) > 6 and f[0] in ("qkv", "o", "gate_up", "down") and f[1].isdigit():
            t[(f[0], int(f[1]), f[2])] = float(f[6]) * 1e-6      # us_med -> s
    return t, bw


def operand_bytes(M, N, K, micro):
    # Elements plus, for MX9, one 8-bit exponent and 8 microexponent bits per 16-element block.
    per = 1 + (2 / 16 if micro else 0)
    return (M + N) * K * per + M * N * 4


def main():
    args = sys.argv[1:]
    launch = 0
    if args[:1] == ["--launch-cycles"]:
        launch, args = int(args[1]), args[2:]
    if len(args) < 2:
        sys.exit(__doc__)
    cyc = sim_cycles([args[0]] + args[2:])
    meas, bw = measured(args[1])
    sec = {k: (v - launch) / CLOCK_HZ for k, v in cyc.items()}
    print(f"Launch latency subtracted: {launch} cycles\n")

    print("## 1. Simulated vs measured kernel time\n")
    print("| kernel | measured us | stock us | stock err | cal us | cal err |")
    print("|---|---:|---:|---:|---:|---:|")
    for s, (layer, M, N, K) in SHAPES.items():
        for m, name in MODES.items():
            t = meas.get((layer, M, name))
            cells = []
            for cfg in ("stock", "cal"):
                x = sec.get(f"{s}-m{m}-{cfg}")
                cells += [f"{x*1e6:.2f}" if x else "-", f"{x/t-1:+.0%}" if x and t else "-"]
            print(f"| {s} {name} | {t*1e6:.2f} | " + " | ".join(cells) + " |" if t else f"| {s} {name} | - | " + " | ".join(cells) + " |")

    print("\n## 2. Validation gate: time relative to INT8 (|error| <= 15%)\n")
    print("| shape | mode | measured | stock | err | cal | err | gate (cal) |")
    print("|---|---|---:|---:|---:|---:|---:|---|")
    gate_ok = True
    for s, (layer, M, N, K) in SHAPES.items():
        base = meas.get((layer, M, "INT8"))
        for m in (1, 2, 3):
            name = MODES[m]
            t = meas.get((layer, M, name))
            row = [s, name, f"{t/base:.2f}x" if t and base else "-"]
            ok = None
            for cfg in ("stock", "cal"):
                a, b = sec.get(f"{s}-m{m}-{cfg}"), sec.get(f"{s}-m0-{cfg}")
                if a and b and t and base:
                    err = (a / b) / (t / base) - 1
                    row += [f"{a/b:.2f}x", f"{err:+.0%}"]
                    if cfg == "cal":
                        ok = abs(err) <= GATE
                else:
                    row += ["-", "-"]
            if ok is False:
                gate_ok = False
            row.append({True: "pass", False: "FAIL", None: "missing"}[ok])
            print("| " + " | ".join(row) + " |")
    print(f"\nGate overall (calibrated, available rows): {'PASS' if gate_ok else 'FAIL'}")

    print("\n## 3. Hardware-scaled MX9 (INT8-k16 instruction stream, calibrated)\n")
    print("Memory: T = max(T_sim, B_MX9/BW) (lower) and T_sim + (B_MX9 - B_INT8)/BW (conservative).\n")
    print("| shape | design | sim us | T us (max .. add) | speedup vs software MX9 (sim) | speedup vs software MX9 (measured) | time / INT8 (measured) |")
    print("|---|---|---:|---|---:|---:|---:|")
    for s, (layer, M, N, K) in SHAPES.items():
        k16 = sec.get(f"{s}-m3-cal")
        mx9_sim = sec.get(f"{s}-m2-cal")
        mx9_meas, int8_meas, k16_meas = (meas.get((layer, M, x)) for x in ("MX9", "INT8", "INT8K16"))
        for design, key in (("late shift / SPT +0", f"{s}-m3-cal"), ("late shift / SPT +1", f"{s}-spt1"), ("Avant-Garde +2", f"{s}-ag2")):
            x = sec.get(key)
            if not x:
                print(f"| {s} | {design} | - | - | - | - | - |")
                continue
            extra = (operand_bytes(M, N, K, True) - operand_bytes(M, N, K, False)) / bw
            lo, hi = max(x, operand_bytes(M, N, K, True) / bw), x + extra
            # Measured-anchored: scale the measured INT8-k16 time by the simulated latency penalty.
            anchored = k16_meas * (x / k16) * (hi / x) if k16 and k16_meas else None
            print(f"| {s} | {design} | {x*1e6:.2f} | {lo*1e6:.2f} .. {hi*1e6:.2f} | "
                  + (f"{mx9_sim/hi:.2f}-{mx9_sim/lo:.2f}x" if mx9_sim else "-") + " | "
                  + (f"{mx9_meas/anchored:.2f}x" if anchored and mx9_meas else "-") + " | "
                  + (f"{anchored/int8_meas:.2f}x" if anchored and int8_meas else "-") + " |")


if __name__ == "__main__":
    main()
