#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the TR-1um PDK: sak-pdk, an xschem inverter of the PDK symbols simulated
# with ngspice, KLayout DRC and LVS of standard cells, directly and through
# sak-drc.sh and sak-lvs.sh.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/077
DEBUG=${DEBUG:-0}

mkdir -p "$WORKDIR"

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# shellcheck source=/dev/null
source sak-pdk-script.sh TR-1um > /dev/null
[ "$PDK" = "TR-1um" ] || fail "sak-pdk did not select TR-1um."
[ "$STD_CELL_LIBRARY" = "tr1um_os_sc_11t" ] || fail "STD_CELL_LIBRARY is '$STD_CELL_LIBRARY'."

[ -f "$SPICE_USERINIT_DIR/.spiceinit" ] || fail "SPICE_USERINIT_DIR '$SPICE_USERINIT_DIR' has no .spiceinit."

# xschem netlist of the inverter testbench with the PDK xschemrc, then ngspice.
# The xschemrc sets local_netlist_dir 1, which overrides -o.
cp "$DIR/inv_tb.sch" "$WORKDIR/"
cd "$WORKDIR" || exit 1
xschem --rcfile "$PDKPATH/libs.tech/xschem/xschemrc" --tcl "set local_netlist_dir 0" -q -x -n -s -o "$WORKDIR" -N inv_tb.spice inv_tb.sch > xschem.log 2>&1
if [ ! -s inv_tb.spice ]; then
    fail "xschem did not write the netlist."
else
    ngspice -b inv_tb.spice > ngspice.log 2>&1 || fail "ngspice failed."
    # Output high at input 0 V, low at input 5 V
    if ! awk '/^RESULT/ { ok = ($2 > 4.9 && $3 < 0.1) } END { exit !ok }' ngspice.log; then
        fail "Inverter DC levels wrong: $(grep '^RESULT' ngspice.log)"
    fi
fi

# KLayout does not set its exit code on a deck error, so the reports are checked.
LIB="$PDKPATH/libs.ref/tr1um_os_sc_11t"
for cell in INV_X1 NAND2 DFFRB; do
    top="tr1um_os_sc_11t__$cell"
    klayout -b -zz -r "$PDKPATH/libs.tech/klayout/tech/drc/run.drc" \
        -rd input="$LIB/gds/tr1um_os_sc_11t.gds" -rd top_cell="$top" \
        -rd report="$WORKDIR/drc_$cell.lyrdb" > "drc_$cell.log" 2>&1
    if [ ! -f "drc_$cell.lyrdb" ]; then
        fail "DRC of $cell wrote no report."
    elif grep -q "<item>" "drc_$cell.lyrdb"; then
        fail "DRC of $cell found violations."
    fi
    klayout -b -zz -r "$PDKPATH/libs.tech/klayout/tech/lvs/run.lvs" \
        -rd input="$LIB/gds/tr1um_os_sc_11t.gds" -rd top_cell="$top" \
        -rd circuit="$LIB/simulation/$top.spice" -rd extracted="$WORKDIR/$cell.extracted" \
        -rd report="$WORKDIR/lvs_$cell.lvsdb" > "lvs_$cell.log" 2>&1
    grep -q "Congratulations! Netlists match" "lvs_$cell.log" || fail "LVS of $cell does not match."
done

# Negative check: NAND2 against its netlist with the width of one NMOS doubled
# must fail
sed '0,/NMOS w=3.4u/s//NMOS w=6.8u/' "$LIB/simulation/tr1um_os_sc_11t__NAND2.spice" > nand2_wrong.spice
grep -q "NMOS w=6.8u" nand2_wrong.spice || fail "Could not write the wrong NAND2 netlist."
klayout -b -zz -r "$PDKPATH/libs.tech/klayout/tech/lvs/run.lvs" \
    -rd input="$LIB/gds/tr1um_os_sc_11t.gds" -rd top_cell=tr1um_os_sc_11t__NAND2 \
    -rd circuit="$WORKDIR/nand2_wrong.spice" -rd extracted="$WORKDIR/neg.extracted" \
    -rd report="$WORKDIR/lvs_neg.lvsdb" > lvs_neg.log 2>&1
grep -q "Netlists don't match" lvs_neg.log || fail "LVS of NAND2 against a wrong netlist did not fail."

# SAK: sak-drc.sh and sak-lvs.sh refuse Magic (TR-1um has no Magic technology)
# and run the KLayout decks with -k, on NAND2 as its own GDS and netlist.
json_get() {
    python3 -c "import json, sys; d = json.load(open(sys.argv[1])); print(eval(sys.argv[2]))" "$1" "$2" 2> /dev/null
}
mkdir -p sak && cd sak || exit 1
CELL=tr1um_os_sc_11t__NAND2
python3 - "$LIB/gds/tr1um_os_sc_11t.gds" "$CELL" <<'PY'
import sys
import klayout.db as db
layout = db.Layout()
layout.read(sys.argv[1])
cell = layout.cell(sys.argv[2])
keep = {cell.cell_index()} | set(cell.called_cells())
for index in [c.cell_index() for c in layout.each_cell()]:
    if index not in keep:
        layout.delete_cell(index)
layout.write(sys.argv[2] + ".gds")
PY
cp "$LIB/simulation/$CELL.spice" "$CELL.cdl"
sak-drc.sh "$CELL" > drc_magic.log 2>&1
RC=$?
[ "$RC" -eq 6 ] || fail "sak-drc.sh with Magic exited with $RC instead of 6."
sak-lvs.sh "$CELL" > lvs_magic.log 2>&1
RC=$?
[ "$RC" -eq 6 ] || fail "sak-lvs.sh with Magic exited with $RC instead of 6."
sak-drc.sh -k --json "$CELL" > drc.json 2> drc.log
[ "$(json_get drc.json "d['reports'][0]['engine']")" = "klayout" ] || fail "sak-drc.sh did not run KLayout DRC."
[ "$(json_get drc.json "d['status']")" = "clean" ] || fail "sak-drc.sh does not report NAND2 as clean."
sak-lvs.sh -k --json "$CELL" > lvs.json 2> lvs.log
# Negative DRC: NAND2 with an M1 strip of 1.0 um width next to it (M1.W1 asks
# for 1.8 um) must report M1.W1, directly and through sak-drc.sh
mkdir -p bad
python3 - "$CELL.gds" "bad/$CELL.gds" <<'PY'
import sys
import klayout.db as db
layout = db.Layout()
layout.read(sys.argv[1])
top = layout.top_cell()
m1 = layout.layer(13, 0)
x0 = top.bbox().right + 10000
top.shapes(m1).insert(db.Box(x0, 0, x0 + 1000, 10000))
layout.write(sys.argv[2])
PY
klayout -b -zz -r "$PDKPATH/libs.tech/klayout/tech/drc/run.drc" \
    -rd input="$WORKDIR/sak/bad/$CELL.gds" -rd top_cell="$CELL" \
    -rd report="$WORKDIR/sak/bad/direct.lyrdb" > bad/direct.log 2>&1
grep -q "M1.W1" bad/direct.lyrdb 2> /dev/null && grep -q "<item>" bad/direct.lyrdb || \
    fail "DRC does not report M1.W1 for the narrow M1 strip."
cp "$CELL.cdl" "bad/$CELL.cdl"
(cd bad && sak-drc.sh -k --json "$CELL" > drc.json 2> drc.log)
[ "$(json_get bad/drc.json "d['status']")" = "findings" ] || fail "sak-drc.sh reports no findings for the narrow M1 strip."
json_get bad/drc.json "' '.join(r['rule'] for rep in d['reports'] for r in rep['rules'])" | grep -q "M1.W1" || \
    fail "sak-drc.sh does not report M1.W1 for the narrow M1 strip."
[ "$(json_get lvs.json "d['match']")" = "True" ] || fail "sak-lvs.sh does not match NAND2 to its netlist."
# LVS from the xschem schematic, which sak-lvs.sh has to netlist first
mkdir -p sch
cp "$LIB/xschem/$CELL.sch" sch/
sak-lvs.sh -k --json -w "$WORKDIR/sak/sch" -s "sch/$CELL.sch" -l "$CELL.gds" -c "$CELL" > sch/lvs.json 2> sch/lvs.log
[ "$(json_get sch/lvs.json "d['match']")" = "True" ] || fail "sak-lvs.sh does not match NAND2 to its schematic."
mkdir -p wrong
cp ../nand2_wrong.spice "wrong/$CELL.cdl"
sak-lvs.sh -k --json -w "$WORKDIR/sak/wrong" -s "wrong/$CELL.cdl" -l "$CELL.gds" -c "$CELL" > wrong/lvs.json 2> wrong/lvs.log
[ "$(json_get wrong/lvs.json "d['match']")" = "False" ] || fail "sak-lvs.sh matches NAND2 against a wrong netlist."
cd "$WORKDIR" || exit 1

if [ "$DEBUG" = "1" ]; then
    tail -n 20 "$WORKDIR"/*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <TR-1um PDK> FAILED."
    exit 1
else
    echo "[INFO] Test <TR-1um PDK> passed."
    exit 0
fi
