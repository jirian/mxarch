#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=ag-accelsim-sim
#SBATCH --partition=l40s
#SBATCH --gres=gpu:nvidia_l40s:1
#SBATCH --cpus-per-task=8
#SBATCH --mem=44G
#SBATCH --time=16:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Accel-Sim trace-driven simulation (CPU only; the GPU is unused, one L40S is the smallest
# allocation with 8 cores; MIG slices allow only 2). RUNS is a file with one simulation per line:
#   <name> <path to kernelslist.g> [extra accel-sim options...]
# Each run writes <OUT>/<name>.log; one per allocated core in parallel.
# RUN_TIMEOUT (timeout(1) duration, e.g. 3h) caps each run; unset means no cap.
set -uo pipefail
RUNS=${RUNS:?set RUNS=<runs file>}
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
A=$BASE/accelsim
OUT=$BASE/runs/accelsim-sim-${SLURM_JOB_ID}
mkdir -p "$OUT"
set +u; source "$A/env.sh"; set -u  # setup_environment.sh reads unset variables
cp "$RUNS" "$0" "$OUT/"
SIM=$A/accel-sim-framework/gpu-simulator
CFG="-config $SIM/gpgpu-sim/configs/tested-cfgs/SM90_H100/gpgpusim.config -config $SIM/configs/tested-cfgs/SM90_H100/trace.config"
RUN_TIMEOUT=${RUN_TIMEOUT:-0}
export SIM CFG OUT RUN_TIMEOUT
run() {
    name=$1; trace=$2; shift 2
    start=$(date +%s)
    # Accel-Sim reads the interconnect file from the working directory.
    mkdir -p "$OUT/$name" && cd "$OUT/$name" && cp "$SIM"/gpgpu-sim/configs/tested-cfgs/SM90_H100/* .
    timeout "${RUN_TIMEOUT:-0}" "$SIM/bin/release/accel-sim.out" $CFG -trace "$trace" "$@" > "$OUT/$name.log" 2>&1
    rc=$?
    printf '%s rc=%d wall=%ds cycles=%s\n' "$name" $rc $(( $(date +%s) - start )) \
        "$(grep -E '^gpu_tot_sim_cycle' "$OUT/$name.log" | tail -1 | awk '{print $3}')"
}
export -f run
grep -v '^#' "$RUNS" | grep -v '^$' | xargs -P ${SLURM_CPUS_PER_TASK:-8} -L 1 bash -c 'run "$@"' _
printf 'Results: %s\n' "$OUT"
