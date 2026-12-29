#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test sak-net2svg.sh, which draws analog netlists with netlistsvg: check_analog.py
# follows the wires by their coordinates and compares the connected pins with the
# netlist, for SPICE, CDL and Spectre. Then the options and wrong input.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/104
DEBUG=${DEBUG:-0}
ERROR=0

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# allow testing a not-yet-installed script version
NET2SVG=${SAK_NET2SVG:-sak-net2svg.sh}

for CASE in "ota.spice ota" "ota.spice vco" "bandgap.cdl bandgap" "gilbert.scs gilbert"; do
    read -r NETLIST NAME <<< "$CASE"
    if ! "$NET2SVG" "$DIR/$NETLIST" "$NAME.svg" "$NAME" > "$NAME.log" 2>&1; then
        fail "sak-net2svg.sh cannot draw $NAME: $(tail -n 1 "$NAME.log")"
        continue
    fi
    python3 "$DIR/check_analog.py" "$DIR/$NETLIST" "$NAME.svg" "$NAME" > "check_$NAME.log" 2>&1 || {
        fail "The drawing of $NAME differs from the netlist."
        head -n 5 "check_$NAME.log"
    }
done
grep -q ">10/1<" ota.svg || fail "The drawing has no transistor sizes."

# The check itself finds a difference
sed 's/^XM4 out x /XM4 out inn /' "$DIR/ota.spice" > other.spice
python3 "$DIR/check_analog.py" other.spice ota.svg ota > check_other.log 2>&1 && fail "check_analog.py accepts the drawing of another netlist."

# Options after -- go to netlistsvg
"$NET2SVG" "$DIR/ota.spice" plain.svg ota -- --no-values > plain.log 2>&1 || fail "sak-net2svg.sh does not accept options of netlistsvg."
grep -q ">10/1<" plain.svg && fail "sak-net2svg.sh does not pass the options to netlistsvg."

# PDK devices are subcircuits, without the PDK they are still transistors
grep -q 'data-kind="pmos"' ota.svg || fail "The transistors of the PDK are not recognized."

"$NET2SVG" missing.spice bad.svg > missing.log 2>&1 && fail "sak-net2svg.sh accepts a missing file."
"$NET2SVG" "$DIR/ota.spice" bad.svg none > none.log 2>&1 && fail "sak-net2svg.sh accepts an unknown subcircuit."
echo "* nothing" > empty.spice
"$NET2SVG" empty.spice bad.svg > empty.log 2>&1 && fail "sak-net2svg.sh accepts a netlist without devices."
"$NET2SVG" -r "$DIR/ota.spice" bad.svg ota > raw.log 2>&1 && fail "sak-net2svg.sh accepts -r for a SPICE netlist."
[ -e bad.svg ] && fail "sak-net2svg.sh writes a file for a wrong input."

if [ "$DEBUG" = 1 ]; then
    cat ./*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-net2svg-analog> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-net2svg-analog> passed."
    exit 0
fi
