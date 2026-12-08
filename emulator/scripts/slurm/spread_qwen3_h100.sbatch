#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-spread-qwen3
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=12
#SBATCH --mem=64G
#SBATCH --time=03:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Coverage check: the grid's 64 x 2048 Wikipedia windows came from the start of
# the text and covered only 14 of its 150 articles. Same settings (MX9
# conversion nearest, FP32 activations, dequantized backend), 64 windows spread
# evenly over the whole text, for all four flattening roundings, plus FP32.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-spread}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/spread-qwen3-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
TEXT="$BASE/data/text/wikipedia-20231101-en-150.txt"
run() { "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --text-file "$TEXT" \
            --model Qwen/Qwen3-8B --context 2048 --windows 64 --spread-windows --rounding nearest \
            --backend dequantized --activation-policy fp32 "$@"; }

run --modes fp32 mx9_hierarchical mx9_flattened --flatten-rounding nearest --output "$RUN_DIR/qwen3-8b-spread-flat-nearest.json"
for rnd in trunc floor even; do
    run --modes mx9_hierarchical mx9_flattened --flatten-rounding "$rnd" --output "$RUN_DIR/qwen3-8b-spread-flat-$rnd.json"
done
printf 'Results: %s\n' "$RUN_DIR"
