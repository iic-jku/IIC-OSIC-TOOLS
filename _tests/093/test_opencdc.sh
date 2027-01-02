#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Patrick Fath
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test opencdc on two clock domain crossings: a crossing through a two-flop
# synchroniser signs off, a crossing without one is reported as an error.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/093

mkdir -p "$WORKDIR"

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# Read one value of the JSON report, e.g. "signoff status" or "coverage verified_unsafe"
report_value() {
    python3 -c 'import json, sys
value = json.load(open(sys.argv[1]))
for key in sys.argv[2:]:
    value = value[int(key)] if isinstance(value, list) else value[key]
print(value)' "$@" 2> /dev/null
}

# The synchronised crossing is found, rated safe, and signs off with exit code 0
opencdc check "$DIR/synced.sv" --top top --format json --out "$WORKDIR/synced.json" --signoff \
    > "$WORKDIR/synced.log" 2>&1 || fail "opencdc did not sign off the synchronised crossing."
[ "$(report_value "$WORKDIR/synced.json" analysis_status)" = "complete" ] || fail "opencdc did not complete the analysis of the synchronised crossing."
[ "$(report_value "$WORKDIR/synced.json" signoff status)" = "PASS" ] || fail "opencdc signoff status of the synchronised crossing is not PASS."
[ "$(report_value "$WORKDIR/synced.json" coverage verified_safe)" = "1" ] || fail "opencdc did not rate the synchronised crossing as safe."
[ "$(report_value "$WORKDIR/synced.json" coverage errors)" = "0" ] || fail "opencdc reported an error for the synchronised crossing."

# The crossing without synchroniser is rated unsafe and fails the signoff with a non-zero exit code
if opencdc check "$DIR/unsynced.sv" --top top --format json --out "$WORKDIR/unsynced.json" --signoff \
    > "$WORKDIR/unsynced.log" 2>&1; then
    fail "opencdc signed off the crossing without synchroniser."
fi
[ "$(report_value "$WORKDIR/unsynced.json" analysis_status)" = "complete" ] || fail "opencdc did not complete the analysis of the crossing without synchroniser."
[ "$(report_value "$WORKDIR/unsynced.json" signoff status)" = "FAIL" ] || fail "opencdc signoff status of the crossing without synchroniser is not FAIL."
[ "$(report_value "$WORKDIR/unsynced.json" coverage verified_unsafe)" = "1" ] || fail "opencdc did not rate the crossing without synchroniser as unsafe."
[ "$(report_value "$WORKDIR/unsynced.json" findings 0 rule_id)" = "CDC001" ] || fail "opencdc did not report rule CDC001 for the crossing without synchroniser."

if [ "${DEBUG:-0}" = "1" ]; then
    cat "$WORKDIR"/*.log "$WORKDIR"/*.json
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <opencdc> FAILED."
    exit 1
else
    echo "[INFO] Test <opencdc> passed."
    exit 0
fi
