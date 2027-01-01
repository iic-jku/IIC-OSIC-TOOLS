#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Patrick Fath
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the device models of ihp-sg13g2 and ihp-sg13cmos5l in ngspice, Xyce and VACASK by value: one current or capacitance per device within 0.5 % of its reference, and m=4 equal to four devices.
# The tests 005 and 011 only look at the exit code of the simulators, and test 036 compares VACASK with ngspice for a few capacitors and the Schottky diode only.
#
# The references are results of the models, not measurements. The test only detects a change, it does not show that a model is right.
# A deliberate change of a model needs a new reference in device_values.py.
# Known defects are listed there with their wrong value and a link. One that is fixed fails the test until its entry is removed.
#
# DEBUG=1 prints every value.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

FAILED=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export OMP_NUM_THREADS=1

for PDK_NAME in ihp-sg13g2 ihp-sg13cmos5l; do
    WORKDIR=${RUNS_DIR}/${RAND}/113/$PDK_NAME
    mkdir -p "$WORKDIR"
    cd "$WORKDIR" || exit 1
    # Selects the .spiceinit of the PDK, which loads the compiled Verilog-A models
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$PDK_NAME" > /dev/null
    python3 "$DIR/device_values.py" || FAILED=1
done

if [ $FAILED -eq 1 ]; then
    echo "[ERROR] Test <device values of the IHP PDKs in ngspice, Xyce and VACASK> FAILED. Check the logs in <${RUNS_DIR}/${RAND}/113>."
    exit 1
else
    echo "[INFO] Test <device values of the IHP PDKs in ngspice, Xyce and VACASK> passed."
    exit 0
fi
