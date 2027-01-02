#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the KLayout DRC deck of ics55 with small structures: for the main rules
# of wells, implants, devices, contacts, metals and vias it has to find the
# structure that fails, and accept the one that just meets the rule, in deep
# mode (the default) and in flat mode.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/110
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="KLayout DRC rules of ics55"
JOBS=$(nproc)
[ "$JOBS" -le 8 ] || JOBS=8

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"
DRC=$PDK_ROOT/ics55/libs.tech/klayout/drc/ics55.drc

python3 "$DIR/drc_rules_ics55.py" write rules.gds rules.txt || fail "cannot write the DRC structures"
PIDS=()
for flat in 0 1; do
    klayout -b -r "$DRC" -rd input=rules.gds -rd topcell=TOP -rd report=rules_flat$flat.lyrdb -rd flat=$flat -rd jobs="$JOBS" > rules_flat$flat.log 2>&1 &
    PIDS+=($!)
done
for pid in "${PIDS[@]}"; do
    wait "$pid" || fail "a DRC run stopped, see rules_flat*.log"
done
for flat in 0 1; do
    grep -q "SVRF: [0-9]* rules executed, 0 failed" rules_flat$flat.log || fail "rules were not executed, see rules_flat$flat.log"
    python3 "$DIR/drc_rules_ics55.py" check rules_flat$flat.lyrdb rules.txt > rules_flat$flat.txt 2>&1 || fail "DRC structures, see rules_flat$flat.txt"
done

echo "[INFO] Test <$NAME> passed."
exit 0
