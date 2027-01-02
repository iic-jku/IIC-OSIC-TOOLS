#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Regression test for the nwell.6 repair of sky130A_mr.drc in install_ciel.sh.
#
# Unrepaired, the deck reported an nwell.6 in sky130_fd_io__gpiov2_amux, a cell its
# exclusion names, on some builds of a chip and not on others, and no small public
# layout reproduces that. So the test checks that the installed deck carries the
# repair, and that a real violation is still reported in a plain cell only.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/079
LOG=$WORKDIR/nwell6.log

mkdir -p "$WORKDIR"
: > "$LOG"

# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null
DECK=$PDKPATH/libs.tech/klayout/drc/sky130A_mr.drc

# nwell.6 items of a report, as "<cell> <count>" lines
nwell6_cells() {
    python3 - "$1" << 'PYEOF'
import re, sys, collections
t = open(sys.argv[1], encoding="utf-8").read()
cells = collections.Counter(re.search(r"<cell>(.*?)</cell>", i).group(1) for i in re.findall(r"<item>(.*?)</item>", t, re.S) if re.search(r"<category>'?nwell\.6'?</category>", i))
for c, n in cells.items():
    print(c, n)
PYEOF
}

run_feol() {
    klayout -b -rd input="$1" -rd report="$2" -rd feol=true -rd beol=false -rd offgrid=false -r "$DECK" >> "$LOG" 2>&1
}

grep -q "dnwell.enclosing(nwell_interact.holes.flatten, 1.03, euclidian)" "$DECK" || ERROR=1
echo "repair in $DECK: $([ $ERROR -eq 0 ] && echo found || echo missing)" >> "$LOG"

python3 "$DIR/nwell6_control.py" "$WORKDIR/control.gds" >> "$LOG" 2>&1 || ERROR=1
run_feol "$WORKDIR/control.gds" "$WORKDIR/control.xml" || ERROR=1
CONTROL=$(nwell6_cells "$WORKDIR/control.xml")
echo "control nwell.6: ${CONTROL:-none}" >> "$LOG"
echo "$CONTROL" | grep -q "^probe_ring " || ERROR=1
echo "$CONTROL" | grep -q "^sky130_fd_io__gpiov2_amux " && ERROR=1

if [ "${DEBUG:-0}" -eq 1 ]; then
    cat "$LOG"
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <KLayout nwell.6 of sky130A_mr.drc> FAILED, see $LOG."
    exit 1
else
    echo "[INFO] Test <KLayout nwell.6 of sky130A_mr.drc> passed."
    exit 0
fi
