#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=avant-garde-mc-models
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=12
#SBATCH --mem=64G
#SBATCH --time=06:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Task accuracy beyond Qwen3-8B: ARC-Challenge test (1172) and HellaSwag
# validation (1000, seed 0) for Qwen3-0.6B/1.7B/4B and Falcon3-7B, exact MX9 vs
# flattening with nearest and even rounding (settings as in eval-rounding).
# MODELS="..." (sbatch --export=ALL,MODELS=...) runs only those models, without the check.
set -euo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
export AVANT_GARDE_PYTHON="$BASE/venv-qwen/bin/python"
export AVANT_GARDE_DATA_ROOT="$BASE/data" AVANT_GARDE_TMP_ROOT="$BASE/tmp" AVANT_GARDE_OFFLINE=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
cd "${SLURM_SUBMIT_DIR:?Submit using sbatch from repo-models}"
source scripts/slurm/environment.sh
RUN_DIR="$BASE/runs/mc-models-${SLURM_JOB_ID}"
mkdir -p "$RUN_DIR"
cp MERGE_COMMIT "$RUN_DIR/git-commit.txt"
EVAL="$BASE/data/eval"
mc() { "$AVANT_GARDE_PYTHON" scripts/mc_eval.py \
            --task arc=$EVAL/arc-challenge-test.jsonl --task hellaswag=$EVAL/hellaswag-validation-1000.jsonl \
            --config hier=mx9_hierarchical:trunc flat-nearest=mx9_flattened:nearest flat-even=mx9_flattened:even "$@"; }
[ -n "${MODELS:-}" ] || mc --model Qwen/Qwen3-0.6B --limit 20 --output "$RUN_DIR/mc-check.json"
for model in ${MODELS:-Qwen/Qwen3-0.6B Qwen/Qwen3-1.7B Qwen/Qwen3-4B tiiuae/Falcon3-7B-Base}; do
    mc --model "$model" --output "$RUN_DIR/mc-$(basename $model).json"
done
printf 'Results: %s\n' "$RUN_DIR"
