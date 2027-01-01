#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Patrick Fath
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the EM stackup of ihp-sg13cmos5l in Palace: inductance and capacitance per length of a TopMetal1 line over Metal1, 6 um wide and 400 um long, at 20 GHz.
# L has to be within 5 % and C within 10 % of a 2D field solver. The line sees the height and the thickness of the metals, a coil above the substrate hardly does: with the stackup of ihp-sg13g2 L is 10 % larger and the test fails.
#
# ihp-sg13cmos5l has no libs.tech/palace of its own. Its stackup is in the folder of ihp-sg13g2.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/114
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="Palace with the stackup of ihp-sg13cmos5l"

fail() {
    echo "[ERROR] Test <$NAME> FAILED. Reason: $1. Check the logs in <$WORKDIR>."
    exit 1
}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"
rm -rf output  # results of an earlier run with the same RAND
# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13cmos5l > /dev/null
STACKUP=${STACKUP:-$PDK_ROOT/ihp-sg13g2/libs.tech/palace/XML_stackup/latest/IHP/SG13CMOS5L_200um.xml}
[ -f "$STACKUP" ] || fail "no stackup $STACKUP"

timeout 300 python3 "$DIR/palace_line.py" model "$STACKUP" > model.log 2>&1 || fail "gds2palace cannot write the model, see model.log"
# mpirun forwards stdin to rank 0, so it gets /dev/null.
timeout 600 run_palace -np 2 config_line.json > palace.log 2>&1 < /dev/null || fail "Palace stopped, see palace.log"
RESULT=$(find output -name port-S.csv | head -1)
[ -s "$RESULT" ] || fail "Palace wrote no S-parameters"
VALUES=$(python3 "$DIR/palace_line.py" check "$RESULT" 2> check.log) || fail "${VALUES:-no values, see check.log}"
[ "$DEBUG" = "1" ] && echo "[INFO] $VALUES"

echo "[INFO] Test <$NAME> passed."
exit 0
