#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-bf16-ref
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=12
#SBATCH --mem=64G
#SBATCH --time=01:30:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# N2: non-flattened MX9 scores a lower perplexity than FP32 on Qwen3-8B. Is that
# specific to FP32, or does a native BF16 model (how Qwen3 is served) do the same?
# Native BF16 on exactly the windows and questions of the FP32 / MX9 references:
#  1. Wikipedia, context 2048, 64 windows   (qwen3-robust-4871871/ctx2048-w64-all.json)
#  2. WikiText-2, context 2048, 64 windows  (eval-rounding-5008194/wikitext-flat-nearest.json)
#  3. ARC-Challenge + HellaSwag             (eval-rounding-5008194/mc.json)
# Check first: the float32 path on 4 windows must reproduce the stored FP32 losses.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-merge}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/bf16-ref-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
{ cat MERGE_COMMIT; echo "plus --model-dtype (mxarch emulator/, BF16 reference)"; } > "$RUN_DIR/git-commit.txt"
EVAL="$BASE/data/eval"
ppl() { "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --model Qwen/Qwen3-8B \
            --context 2048 --rounding nearest --modes fp32 "$@"; }

ppl --text-file "$BASE/data/text/wikipedia-20231101-en-150.txt" --windows 4 \
    --output "$RUN_DIR/check-fp32-wikipedia-w4.json"
"$AVANT_GARDE_PYTHON" - "$RUN_DIR/check-fp32-wikipedia-w4.json" "$BASE/runs/qwen3-robust-4871871/ctx2048-w64-all.json" <<'EOF'
import json, sys
new = json.load(open(sys.argv[1]))["runs"][0]["metrics"]["observations"]["loss_sums"]
old = next(r for r in json.load(open(sys.argv[2]))["runs"] if r["mode"] == "fp32")["metrics"]["observations"]["loss_sums"]
print("float32 regression, 4 windows:", new, "stored:", old[:4])
sys.exit(0 if new == old[:4] else "float32 losses differ from the stored FP32 reference")
EOF

ppl --text-file "$BASE/data/text/wikipedia-20231101-en-150.txt" --windows 64 --model-dtype bfloat16 \
    --output "$RUN_DIR/bf16-wikipedia-ctx2048-w64.json"
ppl --text-file "$EVAL/wikitext-2-raw-v1-validation.txt" --windows 64 --model-dtype bfloat16 \
    --backend dequantized --activation-policy fp32 \
    --output "$RUN_DIR/bf16-wikitext-ctx2048-w64.json"
"$AVANT_GARDE_PYTHON" scripts/mc_eval.py --model Qwen/Qwen3-8B --model-dtype bfloat16 \
    --task arc=$EVAL/arc-challenge-test.jsonl --task hellaswag=$EVAL/hellaswag-validation-1000.jsonl \
    --config bf16=fp32:trunc --output "$RUN_DIR/bf16-mc.json"
printf 'Results: %s\n' "$RUN_DIR"
