#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-act-mx9
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=12
#SBATCH --mem=64G
#SBATCH --time=02:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Qwen3-8B, floor and even flattening with MX9-stored activations (hierarchical
# activation policy), on the grid's windows (Wikipedia, context 2048, 64 windows
# from the start), completing the grid's MX9-activation row (nearest, trunc).
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-models}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/act-mx9-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
TEXT="$BASE/data/text/wikipedia-20231101-en-150.txt"
for rnd in floor even; do
    "$AVANT_GARDE_PYTHON" -m avant_garde.cli gpt2 --device cuda --offline --text-file "$TEXT" \
        --model Qwen/Qwen3-8B --context 2048 --windows 64 --rounding nearest --backend dequantized \
        --activation-policy hierarchical --modes mx9_hierarchical mx9_flattened --flatten-rounding "$rnd" \
        --output "$RUN_DIR/qwen3-8b-act-hierarchical-flat-$rnd.json"
done
printf 'Results: %s\n' "$RUN_DIR"
