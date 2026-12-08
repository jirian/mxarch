#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-floor-even
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=12
#SBATCH --mem=64G
#SBATCH --time=08:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# The two flattening roundings the grid left out, on Qwen3-8B with the grid's
# settings (MX9 conversion nearest, FP32 activations, dequantized backend):
#  floor: two's-complement arithmetic shift, the cheapest flattening when
#         elements are stored in two's complement (rounds toward minus infinity);
#  even:  round half to even.
# Same three measurements as for nearest/trunc: Wikipedia perplexity (context
# 2048, 64 windows), WikiText-2 perplexity (2048, 64), ARC-Challenge test (1172)
# and HellaSwag validation (1000, seed 0) accuracy.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-floor}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/floor-even-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
EVAL="$BASE/data/eval"
ppl() { "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --model Qwen/Qwen3-8B \
            --context 2048 --windows 64 --rounding nearest --backend dequantized \
            --activation-policy fp32 "$@"; }
mc() { "$AVANT_GARDE_PYTHON" scripts/mc_eval.py --model Qwen/Qwen3-8B \
            --task arc=$EVAL/arc-challenge-test.jsonl --task hellaswag=$EVAL/hellaswag-validation-1000.jsonl \
            --config hier=mx9_hierarchical:trunc flat-floor=mx9_flattened:floor \
                     flat-even=mx9_flattened:even "$@"; }

# Fail fast on the new rounding.
ppl --text-file "$BASE/data/text/wikipedia-20231101-en-150.txt" --windows 1 --bootstrap-replicates 10 \
    --modes mx9_flattened --flatten-rounding floor --output "$RUN_DIR/check-floor.json"
mc --limit 20 --output "$RUN_DIR/mc-check.json"
for rnd in floor even; do
    ppl --text-file "$BASE/data/text/wikipedia-20231101-en-150.txt" --modes mx9_hierarchical mx9_flattened \
        --flatten-rounding "$rnd" --output "$RUN_DIR/qwen3-8b-act-fp32-flat-$rnd.json"
    ppl --text-file "$EVAL/wikitext-2-raw-v1-validation.txt" --modes mx9_hierarchical mx9_flattened \
        --flatten-rounding "$rnd" --output "$RUN_DIR/wikitext-flat-$rnd.json"
done
mc --output "$RUN_DIR/mc.json"
printf 'Results: %s\n' "$RUN_DIR"
