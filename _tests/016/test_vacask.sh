#!/bin/bash
# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test VACASK simulation with simple examples.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/016
RESULT=${RUNS_DIR}/${RAND}/016/result_vacask.log

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# check_op <name=value>...: compare node voltages of the operating point (op1.raw) with a tolerance of 20 mV
check_op() {
    python3 - "$@" >> "$RESULT" 2>&1 << 'EOF' || ERROR=1
import sys
from vacask.rawfile import rawread
plot = rawread("op1.raw").get()
bad = 0
for arg in sys.argv[1:]:
    node, want = arg.split("=")
    value = float(plot[node][0])
    print(f"v({node}) = {value:.4f} V, expected {want} V")
    bad |= abs(value - float(want)) > 0.02
sys.exit(bad)
EOF
}

# Run the simulations, each in a directory of its own, since both write op1.raw
mkdir -p gilbert miller
cd gilbert || exit 1
vacask --quiet-progress "$DIR/gilbert.sim" > "$RESULT" 2>&1 || ERROR=1
# the tail current of 40 uA splits evenly over the two 10 kOhm loads at 1.2 V
check_op ifp=1.0 ifn=1.0
cd ../miller || exit 1
vacask --quiet-progress "$DIR/toplevel.sim" >> "$RESULT" 2>&1 || ERROR=1
# the inverting amplifier with 0 V input settles at 0 V
check_op out=0
cd .. || exit 1

# Check if there is an error in the log
if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <VACASK> FAILED. Check the log <$RESULT>."
    exit 1
else
    echo "[INFO] Test <VACASK> passed."
fi

# Cleanup
rm -rf -- "$WORKDIR/gilbert" "$WORKDIR/miller"
exit 0
