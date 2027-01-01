#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that vacask loads the OpenMP build of OpenBLAS, which starts threads only
# for a parallel BLAS call. With the pthreads build, the system default, every
# run held one thread per logical CPU (up to 64). A transient runs with one
# thread, also by the binary's own path (as from PyOPUS with VACASKHOME) and
# with an empty environment, and -b still sets the threads of a harmonic
# balance analysis. Threads and the mapped library are read from /proc. Each deck
# ends with a postprocess step that sleeps: vacask waits for it with its threads
# still running, so the count does not depend on the run time of the analysis.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/075

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# all of these change the thread count of OpenBLAS or of OpenMP
unset OPENBLAS_NUM_THREADS OPENBLAS_DEFAULT_NUM_THREADS GOTO_NUM_THREADS \
    OMP_NUM_THREADS OMP_THREAD_LIMIT OMP_DYNAMIC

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
  postprocess("/bin/sleep", "2")
endc
EOF

# The AM demodulator of VACASK's test_hb5.sim, whose harmonic balance makes
# parallel BLAS calls, with only its HB analysis in the control block
HB5=$TOOLS/vacask/share/doc/vacask/test/test_hb5.sim
if [ -r "$HB5" ]; then
    { sed '/^control/,$d' "$HB5"; echo control
      grep -E '^ *(options hb_|analysis hb1 hb )' "$HB5"
      echo '  postprocess("/bin/sleep", "2")'; echo endc; } > hb.sim
else
    echo "[ERROR] $HB5 is missing."
    ERROR=1
fi

# probe <netlist> <command ...>: run a vacask command on the netlist, print the
# largest thread count, the number of samples and the OpenBLAS library mapped
probe() {
    local net=$1
    shift
    "$@" --no-output -qp "$net" > vacask.log 2>&1 &
    local pid=$! max=0 seen=0 lib="" n st key val
    while [ -r "/proc/$pid/status" ]; do
        # skip the samples taken before env execs vacask
        [[ "$(readlink "/proc/$pid/exe" 2>/dev/null)" == */vacask/bin/vacask ]] || {
            grep -q '^State:.*Z' "/proc/$pid/status" 2>/dev/null && break
            continue
        }
        [ -n "$lib" ] || lib=$(grep -m1 -o '/[^ ]*/libopenblas[^ ]*' "/proc/$pid/maps" 2>/dev/null)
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
    echo "$max $seen ${lib:-none}"
}

# check <label> <expected threads> <netlist> <command ...>
check() {
    local label=$1 want=$2 max seen lib
    shift 2
    read -r max seen lib < <(probe "$@")
    [ "$DEBUG" = 1 ] && echo "[INFO] $label: $max threads in $seen samples, $lib"
    if [ "${seen:-0}" -lt 10 ]; then
        echo "[ERROR] $label: vacask ended after $seen samples, too short to count its threads"
        ERROR=1
    elif [ "$max" != "$want" ] || [[ "$lib" != */openblas-openmp/* ]]; then
        echo "[ERROR] $label: $max threads with $lib, expected $want with the OpenMP build of OpenBLAS ($(nproc) CPUs)"
        ERROR=1
    fi
}

BIN=$TOOLS/vacask/bin/vacask
check "transient" 1 rc.sim vacask
check "transient by the binary's path" 1 rc.sim "$BIN"
check "transient with an empty environment" 1 rc.sim env -i "$BIN"
check "harmonic balance" 1 hb.sim vacask
# on one CPU, OpenBLAS stays single-threaded whatever -b says
check "harmonic balance with -b 2" "$(( $(nproc) < 2 ? 1 : 2 ))" hb.sim vacask -b 2

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <VACASK OpenBLAS threads> FAILED."
    exit 1
else
    echo "[INFO] Test <VACASK OpenBLAS threads> passed."
fi

exit 0
