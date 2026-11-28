#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=ag-accelsim-sim
#SBATCH --partition=mig12gb
#SBATCH --gres=gpu:nvidia_h100_1g.12gb:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=90G
#SBATCH --time=12:00:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Accel-Sim trace-driven simulation (CPU only; the MIG slice is just the cheapest
# allocation unit). RUNS is a file with one simulation per line:
#   <name> <path to kernelslist.g> [extra accel-sim options...]
# Each run writes <OUT>/<name>.log; up to 16 run in parallel.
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
export SIM CFG OUT
run() {
    name=$1; trace=$2; shift 2
    start=$(date +%s)
    # Accel-Sim reads the interconnect file from the working directory.
    mkdir -p "$OUT/$name" && cd "$OUT/$name" && cp "$SIM"/gpgpu-sim/configs/tested-cfgs/SM90_H100/* .
    "$SIM/bin/release/accel-sim.out" $CFG -trace "$trace" "$@" > "$OUT/$name.log" 2>&1
    rc=$?
    printf '%s rc=%d wall=%ds cycles=%s\n' "$name" $rc $(( $(date +%s) - start )) \
        "$(grep -E '^gpu_tot_sim_cycle' "$OUT/$name.log" | tail -1 | awk '{print $3}')"
}
export -f run
grep -v '^#' "$RUNS" | grep -v '^$' | xargs -P 16 -L 1 bash -c 'run "$@"' _
printf 'Results: %s\n' "$OUT"
