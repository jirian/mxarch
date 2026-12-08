#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-spread-gpt2
#SBATCH --partition=l40s
#SBATCH --gres=gpu:nvidia_l40s:1
#SBATCH --cpus-per-task=6
#SBATCH --mem=32G
#SBATCH --time=03:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# GPT-2 S/M/L/XL, grid settings (context 1024, 64 windows, MX9 conversion
# nearest, FP32 activations, dequantized backend):
#  1. coverage: windows spread over the whole text (the grid's covered 7 of 150
#     articles), flattening nearest and trunc;
#  2. the two roundings the grid left out, floor and even, on the grid's windows,
#     so "fails under every rounding" covers all four.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-spread}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/spread-gpt2-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
TEXT="$BASE/data/text/wikipedia-20231101-en-150.txt"
run() { "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --text-file "$TEXT" \
            --context 1024 --windows 64 --rounding nearest --backend dequantized --activation-policy fp32 "$@"; }

for model in gpt2 gpt2-medium gpt2-large gpt2-xl; do
    M="openai-community/$model"
    for rnd in nearest trunc; do
        run --model "$M" --spread-windows --modes mx9_hierarchical mx9_flattened --flatten-rounding "$rnd" \
            --output "$RUN_DIR/$model-spread-flat-$rnd.json"
    done
    for rnd in floor even; do
        run --model "$M" --modes mx9_hierarchical mx9_flattened --flatten-rounding "$rnd" \
            --output "$RUN_DIR/$model-flat-$rnd.json"
    done
done
printf 'Results: %s\n' "$RUN_DIR"
