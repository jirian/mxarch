#!/usr/bin/env python3
"""Analytic fallback model for the mxgemm5 kernels (the method the Avant-Garde authors
described: instruction counts, microbenchmarked rates, measured bandwidth).

Usage: analytic_model.py <timing.txt> <stats dir> [more stats dirs...]

  T = t0 + max(T_issue, T_tensor, T_mem)
  T_issue  = warp instructions / (SMs * 4 schedulers * eta * f)     eta fitted
  T_tensor = MMA instructions / (SMs * r_mma * f)                   r_mma from ubench2
  T_mem    = DRAM bytes / (beta * BW)                               beta fitted, BW measured
  t0       = fixed launch / tail time                               fitted

Warp instruction counts come from the Accel-Sim tracer (<stats dir>/<shape>-m<mode>.stats.csv,
column total_insts). The three parameters are fitted on the 12 measured kernels by least
squares in log time (grid search; minimax and an additive form T = t0 + T_issue + T_mem fit
no better, RMS error 38-55%), then the model faces the same gate as the simulator:
MXINT8 and MX9 time relative to INT8 within 15% on every shape. Hardware-scaled MX9 is the
INT8-k16 instruction stream with MX9's bytes; the model is throughput-only, so it cannot
see 1-2 cycles of extra MMA latency.
"""
import math
import sys
from pathlib import Path

CLOCK_HZ = 1.98e9
SMS = 132
R_MMA = {32: 0.646, 16: 0.975}     # IMMA.16832 / IMMA.16816 warp-instr per cycle per SM (ubench2)
MODES = {0: ("INT8", 32, 0.0), 1: ("MXINT8", 32, 1 / 32), 2: ("MX9", 16, 2 / 16), 3: ("INT8K16", 16, 0.0)}
SHAPES = {"qkv16": ("qkv", 16, 6144, 4096), "o128": ("o", 128, 4096, 4096), "o1024": ("o", 1024, 4096, 4096)}
GATE = 0.15


def measured(path):
    t, bw = {}, None
    for line in Path(path).read_text().splitlines():
        if "streaming-read bandwidth" in line:
            bw = float(line.split("streaming-read bandwidth")[1].split()[0]) * 1e9
        f = line.split()
        if len(f) > 6 and f[0] in ("qkv", "o") and f[1].isdigit():
            t[(f[0], int(f[1]), f[2])] = float(f[6]) * 1e-6
    return t, bw


def warp_insts(dirs):
    w = {}
    for d in dirs:
        for p in Path(d).glob("*.stats.csv"):
            rows = p.read_text().strip().splitlines()[1:]
            w[p.name.split(".")[0]] = sum(int(r.split(",")[-2]) for r in rows)
    return w


def terms(M, N, K, k, scale_bytes, warps):
    mma = max(M, 16) * N * K / (16 * 8 * k)
    dram = (M + N) * K * (1 + scale_bytes) + M * N * 4
    return warps / (SMS * 4 * CLOCK_HZ), mma / (SMS * R_MMA[k] * CLOCK_HZ), dram


def model(p, tr, bw):
    t0, eta, beta = p
    issue, tensor, dram = tr
    return t0 + max(issue / eta, tensor, dram / (beta * bw))


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    meas, bw = measured(sys.argv[1])
    w = warp_insts(sys.argv[2:])
    rows = []                                    # (shape, mode, terms, measured)
    for s, (layer, M, N, K) in SHAPES.items():
        for m, (name, k, sb) in MODES.items():
            key = f"{s}-m{m}"
            if key in w and (layer, M, name) in meas:
                rows.append((s, m, terms(M, N, K, k, sb, w[key]), meas[(layer, M, name)]))

    best = None
    for t0 in [i * 0.5e-6 for i in range(0, 81)]:
        for eta in [i / 100 for i in range(5, 101)]:
            for beta in [i / 100 for i in range(20, 101)]:
                e = sum(math.log(model((t0, eta, beta), tr, bw) / t) ** 2 for _, _, tr, t in rows)
                if best is None or e < best[0]:
                    best = (e, (t0, eta, beta))
    p = best[1]
    rms = math.sqrt(sum((model(p, tr, bw) / t - 1) ** 2 for _, _, tr, t in rows) / len(rows))
    print(f"Fitted on {len(rows)} kernels: t0 = {p[0]*1e6:.2f} us, issue efficiency eta = {p[1]:.2f} "
          f"({4*p[1]:.2f} warp-instr/cycle/SM), DRAM efficiency beta = {p[2]:.2f} ({p[2]*bw/1e9:.0f} GB/s); RMS error {rms:.0%}\n")

    print("## 1. Fit: modelled vs measured kernel time\n")
    print("| kernel | warp instr (M) | issue us | tensor us | mem us | bound | model us | measured us | error |")
    print("|---|---:|---:|---:|---:|---|---:|---:|---:|")
    pred = {}
    for s, m, tr, t in rows:
        x = model(p, tr, bw)
        pred[(s, m)] = x
        parts = {"issue": tr[0] / p[1], "tensor": tr[1], "memory": tr[2] / (p[2] * bw)}
        bound = max(parts, key=parts.get)
        print(f"| {s} {MODES[m][0]} | {w[f'{s}-m{m}']/1e6:.1f} | {parts['issue']*1e6:.1f} | {parts['tensor']*1e6:.1f} | "
              f"{parts['memory']*1e6:.1f} | {bound} | {x*1e6:.1f} | {t*1e6:.1f} | {x/t-1:+.0%} |")

    print("\n## 2. Gate: time relative to INT8 (|error| <= 15%)\n")
    print("| shape | mode | measured | model | err | instr. ratio | gate |")
    print("|---|---|---:|---:|---:|---:|---|")
    ok_all = True
    meas_by = {(s, m): t for s, m, _, t in rows}
    for s in SHAPES:
        if (s, 0) not in pred:
            continue
        for m in (1, 2, 3):
            if (s, m) not in pred:
                continue
            r_meas = meas_by[(s, m)] / meas_by[(s, 0)]
            r_mod = pred[(s, m)] / pred[(s, 0)]
            err = r_mod / r_meas - 1
            ok = abs(err) <= GATE
            ok_all &= ok
            ir = w[f"{s}-m{m}"] / w[f"{s}-m0"]
            print(f"| {s} | {MODES[m][0]} | {r_meas:.2f}x | {r_mod:.2f}x | {err:+.0%} | {ir:.2f}x | {'pass' if ok else 'FAIL'} |")
    print(f"\nGate overall: {'PASS' if ok_all else 'FAIL'}")

    print("\n## 3. Hardware-scaled MX9: INT8-k16 instruction stream, MX9 bytes\n")
    print("| shape | model us | time / INT8 (model) | speedup vs software MX9 (model) | same, measured times x model ratio |")
    print("|---|---:|---:|---:|---:|")
    for s, (layer, M, N, K) in SHAPES.items():
        if f"{s}-m3" not in w:
            continue
        x = model(p, terms(M, N, K, 16, MODES[2][2], w[f"{s}-m3"]), bw)
        print(f"| {s} | {x*1e6:.1f} | {x/pred[(s, 0)]:.2f}x | {pred[(s, 2)]/x:.2f}x | {meas_by[(s, 2)]/(meas_by[(s, 0)]*x/pred[(s, 0)]):.2f}x |")


if __name__ == "__main__":
    main()
