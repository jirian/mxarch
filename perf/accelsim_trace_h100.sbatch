#!/bin/bash
#SBATCH --account=cs471
#SBATCH --job-name=ag-accelsim-trace
#SBATCH --partition=h100
#SBATCH --gres=gpu:nvidia_h100:1
#SBATCH --cpus-per-task=8
#SBATCH --mem=44G
#SBATCH --time=01:30:00
#SBATCH --output=/work/cs-471/mixedprecisionarchitects/avant-garde/runs/slurm-%x-%j.out

# Benchmarking methodology, GPU part:
#  1. ubench2: instruction latency/throughput incl. IMMA.16816 (k16), to calibrate
#     Accel-Sim's tensor unit (SM90_H100 ships 12-cycle latency, same for k16/k32).
#  2. mxgemm5: the mxgemm4 kernels timed with a cold L2 (rotating copies > 256 MB),
#     median/min/max over trials, plus a cuBLASLt INT8 reference.
#  3. Accel-Sim NVBit traces of INT8 / MXINT8 / MX9 / INT8K16 on three Qwen3-8B shapes
#     (decode qkv M=16, o M=128, prefill o M=1024) for simulator validation.
set -uo pipefail
BASE=/work/cs-471/mixedprecisionarchitects/avant-garde
A=$BASE/accelsim
DIR=$BASE/perf/mxgemm
OUT=$BASE/runs/accelsim-trace-${SLURM_JOB_ID}
mkdir -p "$OUT/traces"
set +u; source "$A/env.sh"; set -u  # setup_environment.sh reads unset variables
cp "$DIR/mxgemm5.cu" "$DIR/ubench2.cu" "$0" "$OUT/" 2>/dev/null
nvidia-smi --query-gpu=name,driver_version,clocks.sm,clocks.max.sm,clocks.mem,power.limit,temperature.gpu --format=csv | tee "$OUT/gpu.csv"

cd "$DIR"
nvcc -O3 -std=c++17 -arch=sm_90 -lineinfo -o ubench2 ubench2.cu || exit 1
nvcc -O3 -std=c++17 -arch=sm_90 -lineinfo -o mxgemm5 mxgemm5.cu -lcublasLt || exit 1
cuobjdump -sass ubench2 | grep -oE "IMMA\.[0-9A-Z.]+|HMMA\.[0-9A-Z.]+" | sort | uniq -c | tee "$OUT/ubench2_sass.txt"
for r in 1 2 3; do ./ubench2 | tee "$OUT/ubench2-rep$r.txt"; done

# Clock and temperature sampled during the timing run.
nvidia-smi --query-gpu=timestamp,clocks.sm,clocks.mem,temperature.gpu,power.draw --format=csv -lms 500 > "$OUT/clocks.csv" &
SMI=$!
./mxgemm5 | tee "$OUT/timing.txt"
echo "mxgemm5 exit ${PIPESTATUS[0]}"
kill $SMI

TRACER=$A/accel-sim-framework/util/tracer_nvbit/tracer_tool
for spec in "qkv16 16 6144 4096" "o128 128 4096 4096" "o1024 1024 4096 4096"; do
    set -- $spec
    for mode in 0 1 2 3; do
        name=$1-m$mode
        mkdir -p "$OUT/traces/$name"
        ( export TRACES_FOLDER="$OUT/traces/$name" CUDA_INJECTION64_PATH=$TRACER/tracer_tool.so
          LD_PRELOAD=$TRACER/tracer_tool.so ./mxgemm5 --trace $mode $2 $3 $4 ) > "$OUT/traces/$name.log" 2>&1
        echo "$name trace exit $?"; tail -1 "$OUT/traces/$name.log"
        TD=$(dirname "$(find "$OUT/traces/$name" -name 'kernelslist*' | head -1)")
        $TRACER/traces-processing/post-traces-processing "$TD" -j 8 > "$OUT/traces/$name.post.log" 2>&1
        echo "$name post exit $?"; du -sh "$OUT/traces/$name"
    done
done
printf 'Results: %s\n' "$OUT"
