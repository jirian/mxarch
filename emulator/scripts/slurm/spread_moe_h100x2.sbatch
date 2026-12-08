#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-spread-moe
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:2
#SBATCH --cpus-per-task=12
#SBATCH --mem=64G
#SBATCH --time=03:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Qwen3-30B-A3B coverage check: the 16 x 2048 windows of moe-rounding covered only
# 4 of the 150 articles. Same settings, 32 windows spread over the whole text,
# flattening nearest and trunc.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-spread}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/spread-moe-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
TEXT="$BASE/data/text/wikipedia-20231101-en-150.txt"
run() { "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --text-file "$TEXT" \
            --model Qwen/Qwen3-30B-A3B --device-map auto --no-weight-cache --context 2048 --windows 32 \
            --spread-windows --rounding nearest --backend dequantized --activation-policy fp32 "$@"; }

for rnd in nearest trunc; do
    run --modes mx9_hierarchical mx9_flattened --flatten-rounding "$rnd" --output "$RUN_DIR/moe-spread-flat-$rnd.json"
done
printf 'Results: %s\n' "$RUN_DIR"
