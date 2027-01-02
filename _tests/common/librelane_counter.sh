# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Sourced by the LibreLane smoke tests 001, 004, 007, 018, 019 and 053. They run the counter in common/counter through LibreLane with different PDKs.
# shellcheck shell=bash

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

# finish <reason>: print the verdict of test $TEST_NAME and exit, an empty reason means that it passed
finish() {
    if [ -n "$1" ]; then
        echo "[ERROR] Test <$TEST_NAME> FAILED ($1). Check the logs <$LOG> and <$STDERR_LOG>."
        exit 1
    fi
    echo "[INFO] Test <$TEST_NAME> passed."
    exit 0
}

# copy_counter <dir> <test dir>: copy the design, files in the test directory replace the common ones
copy_counter() {
    mkdir -p "$1"
    cp "$COMMON_DIR"/counter/* "$1"/
    find "$2" -maxdepth 1 -type f ! -name 'test*.sh' -exec cp {} "$1" \;
}

# run_counter <test dir> <pdk> <standard cells> <librelane options>...: run the flow and finish the test if it failed.
# Sets WORKDIR, LOG, STDERR_LOG and FINAL_DIR (the directory "final" of the run).
run_counter() {
    local dir=$1 pdk=$2 scl=$3 rc
    shift 3
    WORKDIR=${RUNS_DIR}/${RAND}/$(basename "$dir")
    LOG=$WORKDIR/librelane.log
    STDERR_LOG=$WORKDIR/librelane.stderr.log
    copy_counter "$WORKDIR" "$dir"

    command -v librelane > /dev/null 2>&1 || finish "LibreLane is not installed"
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$pdk" "$scl" > /dev/null
    [ -d "$PDK_ROOT/$pdk/libs.ref/$scl" ] || finish "$scl is not installed in $PDK_ROOT/$pdk"

    librelane "$@" "$WORKDIR/counter.json" > "$LOG" 2> "$STDERR_LOG"
    rc=$?

    # Grepping the stdout log for "ERROR" is not enough on its own. A step that dies from an uncaught exception prints its traceback on stderr and leaves no "ERROR" in the stdout log, and the error.log of the run stays empty.
    # Test 019 passed that way over a flow that crashed in its last step (gzipped Liberty, see install_eda.sh). Check the exit code, both logs, and that the flow reached its end.
    [ "$rc" -eq 0 ] || finish "librelane exited with $rc"
    grep -q "ERROR" "$LOG" && finish "ERROR in the stdout log"
    grep -q "Traceback (most recent call last)" "$STDERR_LOG" && finish "Python traceback in the stderr log"
    # The flow writes final/metrics.json only after the last step it runs, so a missing one means the run stopped early.
    FINAL_DIR=$(find "$WORKDIR/runs" -maxdepth 2 -type d -name final -print -quit 2> /dev/null)
    [ -f "$FINAL_DIR/metrics.json" ] || finish "the flow produced no final/metrics.json"
    # A flow that fell back to another library would pass all of the above
    grep -q "${scl}__\|${scl%_stdcell}_" "$FINAL_DIR/nl/counter.nl.v" || finish "the final netlist has no $scl cells"
}
