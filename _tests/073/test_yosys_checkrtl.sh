#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the checkrtl Yosys plugin: it loads by name, finds its black-box
# models, reports an undriven signal and a clock domain crossing without a
# synchroniser, and stays silent on a clean design and a synchronised crossing.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/073

mkdir -p "$WORKDIR"

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# The models come from the checkrtl_models directory linked into the share
# directory of yosys (also embedded in the plugin, so -list alone cannot tell)
[ -d "$TOOLS/yosys/share/yosys/checkrtl_models" ] || fail "checkrtl_models missing in the yosys share directory."
yosys -Q -m checkrtl -p "checkrtl_models -list" > "$WORKDIR/models.log" 2>&1 || fail "checkrtl_models -list did not run."
grep -q "BUFGMUX" "$WORKDIR/models.log" || fail "checkrtl_models -list does not list BUFGMUX."

# The undriven wire is reported (the exit code is not checked, a violation may set it)
yosys -Q -m checkrtl -p "read_verilog $DIR/undriven.v; hierarchy -check -top top; checkrtl -rule undriven -json $WORKDIR/undriven.json" \
    > "$WORKDIR/undriven.log" 2>&1
grep -Eq "^[[:space:]]*undriven[[:space:]]+1[[:space:]]" "$WORKDIR/undriven.log" || fail "checkrtl did not report the undriven signal."
[ -s "$WORKDIR/undriven.json" ] || fail "checkrtl did not write the JSON report."

# The clean design passes without an undriven violation
yosys -Q -m checkrtl -p "read_verilog $DIR/clean.v; hierarchy -check -top top; checkrtl -rule undriven" \
    > "$WORKDIR/clean.log" 2>&1 || fail "checkrtl failed on the clean design."
grep -Eq "^[[:space:]]*undriven[[:space:]]+[1-9]" "$WORKDIR/clean.log" && fail "checkrtl reported an undriven signal in the clean design."

# Rule cdc on the crossings of the opencdc test (93): -expect sets the exit code
yosys -Q -m checkrtl -p "read_verilog -sv $DIR/../093/unsynced.sv; hierarchy -check -top top; checkrtl -rule cdc -expect cdc 1" \
    > "$WORKDIR/unsynced.log" 2>&1 || fail "checkrtl did not report the crossing without synchroniser."
yosys -Q -m checkrtl -p "read_verilog -sv $DIR/../093/synced.sv; hierarchy -check -top top; checkrtl -rule cdc -expect cdc 0" \
    > "$WORKDIR/synced.log" 2>&1 || fail "checkrtl did not accept the synchronised crossing."

if [ "${DEBUG:-0}" = "1" ]; then
    cat "$WORKDIR"/*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <yosys checkrtl plugin> FAILED."
    exit 1
else
    echo "[INFO] Test <yosys checkrtl plugin> passed."
    exit 0
fi
