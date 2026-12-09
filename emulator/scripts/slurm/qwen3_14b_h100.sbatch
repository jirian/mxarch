#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-qwen3-14b
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=90G
#SBATCH --time=05:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Qwen3-14B, the next size up from 8B. FP32 weights (59 GB) leave no room for
# cached quantized copies, so weights are re-quantized on each use.
# Settings as in spread-qwen3: Wikipedia text, context 2048, windows spread over
# the whole text, MX9 conversion nearest, FP32 activations, dequantized backend.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-models}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/qwen3-14b-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
TEXT="$BASE/data/text/wikipedia-20231101-en-150.txt"
run() { "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --text-file "$TEXT" \
            --context 2048 --spread-windows --rounding nearest --backend dequantized --activation-policy fp32 "$@"; }
sweep() { # model tag windows [extra args]: fail-fast window, then FP32 + all four flattening roundings
    local model=$1 tag=$2 windows=$3; shift 3
    run --model "$model" --windows 1 --bootstrap-replicates 10 --modes mx9_flattened --flatten-rounding even "$@" \
        --output "$RUN_DIR/check-$tag.json"
    run --model "$model" --windows "$windows" --modes fp32 mx9_hierarchical mx9_flattened --flatten-rounding nearest "$@" \
        --output "$RUN_DIR/$tag-spread-flat-nearest.json"
    for rnd in trunc floor even; do
        run --model "$model" --windows "$windows" --modes mx9_hierarchical mx9_flattened --flatten-rounding "$rnd" "$@" \
            --output "$RUN_DIR/$tag-spread-flat-$rnd.json"
    done
}
sweep Qwen/Qwen3-14B qwen3-14b 64 --no-weight-cache
printf 'Results: %s\n' "$RUN_DIR"
