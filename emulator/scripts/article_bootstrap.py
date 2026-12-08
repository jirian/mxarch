"""Article-level (cluster) bootstrap for the Wikipedia perplexity results.

The evaluation text concatenates 150 Wikipedia articles and is cut into
disjoint token windows from its start, so the scored windows cover only the
first few articles and neighbouring windows come from the same article.
Step 1 (needs `datasets`, `tokenizers`, `numpy`; downloads the dump rows and
the tokenizers): rebuild the text, check its SHA-256 against the runs,
tokenize it, check each window set's scored-input hash, and assign every
window to the article holding most of its tokens. Step 2: for every archived
run with both modes on one of these window sets, resample articles instead of
windows (2,000 replicates, paired, 95% percentile interval) next to the
window bootstrap of grid_summary.py.
Usage: python article_bootstrap.py RESULTS_RUNS_DIR OUT_DIR
Writes OUT_DIR/window_articles.json (cached) and prints a TSV.
"""
import glob
import hashlib
import json
import math
import random
import sys
from pathlib import Path

TEXT_SHA = "a45d4142ba7ac2ffcf88a782f705b8dd63b521e301443f94aada53ea53960243"
REPLICATES = 2000


def build_windows():
    import numpy as np
    from datasets import load_dataset
    from tokenizers import Tokenizer
    texts = []
    for row in load_dataset("wikimedia/wikipedia", "20231101.en", split="train",
                            streaming=True, revision="main"):
        if len(row["text"]) >= 8000:
            texts.append(row["text"].strip())
            if len(texts) == 150:
                break
    text = "\n\n".join(texts)
    assert hashlib.sha256(text.encode()).hexdigest() == TEXT_SHA, "text differs from the evaluated one"
    starts = np.cumsum([0] + [len(t) + 2 for t in texts[:-1]])
    result = {}
    for name, repo, shapes in (("qwen3", "Qwen/Qwen3-8B", [(2048, 64), (8192, 16), (2048, 16)]),
                               ("gpt2", "openai-community/gpt2", [(1024, 64), (1024, 32)])):
        enc = Tokenizer.from_pretrained(repo).encode(text, add_special_tokens=False)
        ids = np.array(enc.ids, dtype=np.int64)
        article = np.searchsorted(starts, np.array([o[0] for o in enc.offsets]), side="right") - 1
        for ctx, w in shapes:
            n = min(w, len(ids) // ctx)
            arts = article[: n * ctx].reshape(n, ctx)
            result[f"{name}-{ctx}-{w}"] = {
                "hash": hashlib.sha256(ids[: n * ctx].reshape(n, ctx).tobytes()).hexdigest()[:12],
                "major": [int(np.bincount(a).argmax()) for a in arts],
                "spans": [sorted(set(a.tolist())) for a in arts]}
    return result


def ppl(losses, tokens, idx):
    return math.exp(sum(losses[i] for i in idx) / sum(tokens[i] for i in idx))


def interval(hl, ht, fl, ft, groups):
    rng = random.Random(0)
    keys = sorted(groups)
    samples = []
    for _ in range(REPLICATES):
        idx = [i for g in (rng.choice(keys) for _ in keys) for i in groups[g]]
        samples.append(100 * (ppl(fl, ft, idx) / ppl(hl, ht, idx) - 1))
    samples.sort()
    return samples[int(0.025 * REPLICATES)], samples[int(0.975 * REPLICATES) - 1]


def main():
    runs_dir, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    cache = out / "window_articles.json"
    if not cache.exists():
        cache.write_text(json.dumps(build_windows()))
    sets = json.loads(cache.read_text())
    print("run\twindows\tarticles\tdelta_pct\twindow_ci_lo\twindow_ci_hi\tarticle_ci_lo\tarticle_ci_hi")
    for path in sorted(glob.glob(str(runs_dir / "*" / "*.json"))):
        try:
            d = json.load(open(path))
        except (json.JSONDecodeError, UnicodeDecodeError):
            continue
        if not isinstance(d, dict) or "runs" not in d or "dataset" not in d:
            continue
        runs = {r["mode"]: r["metrics"] for r in d["runs"]}
        if not {"mx9_hierarchical", "mx9_flattened"} <= runs.keys():
            continue
        h, f = runs["mx9_hierarchical"]["observations"], runs["mx9_flattened"]["observations"]
        hl, ht, fl, ft = h["loss_sums"], h["token_counts"], f["loss_sums"], f["token_counts"]
        digest = d["dataset"].get("scored_input_sha256", "")[:12]
        match = [s for s in sets.values() if s["hash"] == digest and len(s["major"]) == len(hl)]
        if not match:
            continue
        articles = {}
        for i, a in enumerate(match[0]["major"]):
            articles.setdefault(a, []).append(i)
        n = len(hl)
        delta = 100 * (ppl(fl, ft, range(n)) / ppl(hl, ht, range(n)) - 1)
        wlo, whi = interval(hl, ht, fl, ft, {i: [i] for i in range(n)})
        alo, ahi = interval(hl, ht, fl, ft, articles)
        name = "/".join(Path(path).parts[-2:])
        print(f"{name}\t{n}\t{len(articles)}\t{delta:.2f}\t{wlo:.2f}\t{whi:.2f}\t{alo:.2f}\t{ahi:.2f}")


if __name__ == "__main__":
    main()
