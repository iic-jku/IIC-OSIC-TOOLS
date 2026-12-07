#!/bin/bash
# SPDX-FileCopyrightText: 2026 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that vacask runs with one OpenBLAS thread unless the caller sets
# OPENBLAS_NUM_THREADS or -b. Without the wrapper of install_links.sh, the
# image's pthread OpenBLAS keeps one thread per logical CPU (up to 64) for the
# whole run. The thread count is sampled from /proc while a transient runs.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/75

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# all of these change the thread count of OpenBLAS or of nproc
unset OPENBLAS_NUM_THREADS OPENBLAS_DEFAULT_NUM_THREADS GOTO_NUM_THREADS \n    OMP_NUM_THREADS OMP_THREAD_LIMIT

cat > rc.sim <<'EOF'
RC transient long enough to sample its threads

ground 0
load "resistor.osdi"
load "capacitor.osdi"
model resistor resistor
model capacitor capacitor
model vsource vsource

v1 (a 0) vsource type="sine" sinedc=0 ampl=1 freq=1k
r1 (a b) resistor r=1k
c1 (b 0) capacitor c=1u

control
  analysis tran1 tran stop=10m step=20n maxstep=20n
endc
EOF

# probe [VAR=value ...] [-- vacask options]: run vacask, print the largest
# thread count, the number of samples and the OPENBLAS_NUM_THREADS it saw
probe() {
    local envs=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do
        envs+=("$1")
        shift
    done
    [ "${1:-}" = -- ] && shift
    env "${envs[@]}" vacask "$@" --no-output -qp rc.sim > vacask.log 2>&1 &
    local pid=$! max=0 seen=0 blas="" n st key val
    while [ -r "/proc/$pid/status" ]; do
        # skip the samples taken while the wrapper script still runs
        [[ "$(readlink "/proc/$pid/exe" 2>/dev/null)" == */vacask/bin/vacask ]] || {
            grep -q '^State:.*Z' "/proc/$pid/status" 2>/dev/null && break
            continue
        }
        if [ -z "$blas" ]; then
            blas=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^OPENBLAS_NUM_THREADS=//p')
            blas=${blas:-unset}
        fi
        n="" st=""
        while read -r key val _; do
            case "$key" in
                State:) st=$val ;;
                Threads:) n=$val ;;
            esac
        done 2>/dev/null < "/proc/$pid/status"
        [ -n "$n" ] && [ "$st" != Z ] || break
        seen=$((seen + 1))
        [ "$n" -gt "$max" ] && max=$n
    done
    if ! wait "$pid"; then
        echo "[ERROR] vacask failed:" >&2
        cat vacask.log >&2
        max=-1
    fi
    echo "$max $seen ${blas:-unset}"
}

# check <label> <expected threads> <expected OPENBLAS_NUM_THREADS> [probe args]
check() {
    local label=$1 want_n=$2 want_blas=$3 max seen blas
    shift 3
    read -r max seen blas < <(probe "$@")
    [ "$DEBUG" = 1 ] && echo "[INFO] $label: $max threads in $seen samples, OPENBLAS_NUM_THREADS=$blas"
    if [ "${seen:-0}" -lt 10 ]; then
        echo "[ERROR] $label: vacask ended after $seen samples, too short to count its threads"
        ERROR=1
    elif [ "$max" != "$want_n" ] || [ "$blas" != "$want_blas" ]; then
        echo "[ERROR] $label: $max threads with OPENBLAS_NUM_THREADS=$blas, expected $want_n with $want_blas ($(nproc) CPUs)"
        ERROR=1
    fi
}

NPROC=$(nproc)
check "default" 1 1
# a value set by the caller is kept, OpenBLAS caps it at the CPU count
check "caller's value" "$(( NPROC < 2 ? 1 : 2 ))" 2 OPENBLAS_NUM_THREADS=2
# -b raises the count, -b 0 leaves it to OpenBLAS (one per CPU, up to 64)
check "-b 2" 2 1 -- -b 2
check "-b 0" "$(( NPROC < 64 ? NPROC : 64 ))" unset -- -b 0
check "--blas-ncpu 0" "$(( NPROC < 64 ? NPROC : 64 ))" unset -- --blas-ncpu 0

# the wrapper also runs without $TOOLS
if ! env -i "$(command -v vacask)" -h > /dev/null 2>&1; then
    echo "[ERROR] vacask does not start with an empty environment (env -i)."
    ERROR=1
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <VACASK OpenBLAS threads> FAILED."
    exit 1
else
    echo "[INFO] Test <VACASK OpenBLAS threads> passed."
fi

exit 0
