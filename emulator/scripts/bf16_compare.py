#!/usr/bin/env python3
"""N2: native BF16 Qwen3-8B against the FP32 and MX9 references, paired on identical inputs.

Usage: bf16_compare.py <bf16 run dir> <qwen3-robust run dir> <eval-rounding run dir>

Perplexity: percent change with a 95% paired bootstrap over windows (2,000 replicates,
seed 0). Multiple choice: accuracy difference in points, paired bootstrap over questions.
"""
import json
import math
import random
import sys
from pathlib import Path

REPS, SEED = 2000, 0


def runs(path):
    d = json.load(open(path))
    return d["dataset"]["scored_input_sha256"], {r["mode"] if d.get("model_dtype", "float32") == "float32"
                                                 else "bf16": r["metrics"]["observations"] for r in d["runs"]}


def ppl(obs, idx):
    return math.exp(sum(obs["loss_sums"][i] for i in idx) / sum(obs["token_counts"][i] for i in idx))


def ppl_delta(a, b):
    n = len(a["loss_sums"])
    rng = random.Random(SEED)
    full = range(n)
    point = 100 * (ppl(a, full) / ppl(b, full) - 1)
    reps = sorted(100 * (ppl(a, s) / ppl(b, s) - 1)
                  for s in ([rng.randrange(n) for _ in full] for _ in range(REPS)))
    return point, reps[int(0.025 * REPS)], reps[int(0.975 * REPS) - 1]


def acc_delta(a, b):
    n = len(a)
    rng = random.Random(SEED)
    point = 100 * (sum(a) - sum(b)) / n
    reps = []
    for _ in range(REPS):
        s = [rng.randrange(n) for _ in range(n)]
        reps.append(100 * sum(a[i] - b[i] for i in s) / n)
    reps.sort()
    return point, reps[int(0.025 * REPS)], reps[int(0.975 * REPS) - 1]


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    bf16, robust, evalr = map(Path, sys.argv[1:])
    print("## Perplexity, Qwen3-8B, context 2048, 64 windows\n")
    print("| text | FP32 | BF16 | MX9 (hier.) | BF16 vs FP32 | MX9 vs FP32 | MX9 vs BF16 |")
    print("|---|---:|---:|---:|---:|---:|---:|")
    for name, new, ref in (("Wikipedia", "bf16-wikipedia-ctx2048-w64.json", robust / "ctx2048-w64-all.json"),
                           ("WikiText-2", "bf16-wikitext-ctx2048-w64.json", evalr / "wikitext-flat-nearest.json")):
        sha_b, b = runs(bf16 / new)
        sha_r, r = runs(ref)
        if sha_b != sha_r:
            sys.exit(f"{name}: scored inputs differ ({sha_b[:12]} vs {sha_r[:12]})")
        f32, hier, b16 = r["fp32"], r["mx9_hierarchical"], b["bf16"]
        all_ = range(len(f32["loss_sums"]))
        cell = lambda d: f"{d[0]:+.2f}% [{d[1]:+.2f}, {d[2]:+.2f}]"
        print(f"| {name} | {ppl(f32, all_):.3f} | {ppl(b16, all_):.3f} | {ppl(hier, all_):.3f} | "
              f"{cell(ppl_delta(b16, f32))} | {cell(ppl_delta(hier, f32))} | {cell(ppl_delta(hier, b16))} |")

    mc_b = json.load(open(bf16 / "bf16-mc.json"))["configs"]["bf16"]
    mc_r = json.load(open(evalr / "mc.json"))["configs"]
    print("\n## Multiple choice, accuracy (points)\n")
    print("| task | metric | FP32 | BF16 | MX9 (hier.) | BF16 vs FP32 | MX9 vs BF16 |")
    print("|---|---|---:|---:|---:|---:|---:|")
    for task in ("arc", "hellaswag"):
        for k, key in ((0, "acc"), (1, "acc_norm")):
            col = lambda c: [x[k] for x in c["correct"][task]]
            f32, b16, hier = col(mc_r["fp32"]), col(mc_b), col(mc_r["hier"])
            cell = lambda d: f"{d[0]:+.2f} [{d[1]:+.2f}, {d[2]:+.2f}]"
            print(f"| {task} | {key} | {100*sum(f32)/len(f32):.2f} | {100*sum(b16)/len(b16):.2f} | "
                  f"{100*sum(hier)/len(hier):.2f} | {cell(acc_delta(b16, f32))} | {cell(acc_delta(hier, b16))} |")


if __name__ == "__main__":
    main()
