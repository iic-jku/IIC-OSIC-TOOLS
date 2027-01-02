#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the KLayout decks of nangate45 and the LVS deck of ics55:
# * nangate45.drc finds a failing structure of every rule and accepts one that
#   just meets the rule, in deep and in flat mode
# * every cell of the Nangate library passes DRC and matches its CDL
# * both LVS decks reject swapped ports, a wrong multiplier, rails that are not
#   connected, a macro without devices and a short between two transistor stacks,
#   and match the good twin
# The Verilog models compile and drive the right outputs.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/107
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="KLayout decks and Verilog models of nangate45"
JOBS=$(nproc)
[ "$JOBS" -le 16 ] || JOBS=16

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"/{cells,cases}
cd "$WORKDIR" || fail "cannot enter $WORKDIR"
PDKPATH=$PDK_ROOT/nangate45
REF=$PDKPATH/libs.ref/NangateOpenCellLibrary
LIB=NangateOpenCellLibrary
DRC=$PDKPATH/libs.tech/klayout/drc/nangate45.drc
export LVS=$PDKPATH/libs.tech/klayout/lvs/nangate45.lvs GDS=$REF/gds/$LIB.gds CDL=$REF/cdl/$LIB.cdl

# --- The same cells and pins in all views, also of ics55
VIEWS=()
for ref in "$REF" "$PDK_ROOT"/ics55/libs.ref/ICsprout55_SC9T_BASIC_{SVT,HVT,LVT}; do
    VIEWS+=("views_$(basename "$ref").txt")
    python3 "$DIR/cell_views.py" "$ref" > "${VIEWS[-1]}" 2>&1 || echo "[ERROR] $ref" >> "${VIEWS[-1]}" &
done
wait
[ "$(cat "${VIEWS[@]}" | grep -c " cells, 0 differences")" -ge 42 ] && ! grep -q "ERROR" "${VIEWS[@]}" || fail "the views of the cells differ, see views_*.txt"

# --- DRC: a failing and a passing structure per rule
python3 "$DIR/drc_rules.py" write rules.gds rules.txt || fail "cannot write the DRC structures"
PIDS=()
for mode in deep flat; do
    klayout -b -r "$DRC" -rd input=rules.gds -rd report=rules_$mode.lyrdb -rd run_mode=$mode > rules_$mode.log 2>&1 &
    PIDS+=($!)
done
# --- DRC of all cells
python3 - "$GDS" <<'EOF' || fail "cannot read the cells"
import sys
import klayout.db as db
layout = db.Layout()
layout.read(sys.argv[1])
cells = sorted(layout.top_cells(), key=lambda c: c.name)
top = layout.create_cell("CELLS")
for n, cell in enumerate(cells):
    top.insert(db.DCellInstArray(cell.cell_index(), db.DTrans(db.DVector(n % 12 * 30, n // 12 * 5))))
layout.write("cells.gds")
open("cells.txt", "w").writelines(cell.name + "\n" for cell in cells)
EOF
klayout -b -r "$DRC" -rd input=cells.gds -rd report=cells.lyrdb > cells.log 2>&1 &
PIDS+=($!)
for pid in "${PIDS[@]}"; do
    wait "$pid" || fail "a DRC run stopped, see rules_*.log and cells.log"
done
for mode in deep flat; do
    python3 "$DIR/drc_rules.py" check rules_$mode.lyrdb rules.txt > rules_$mode.txt 2>&1 || fail "DRC structures, see rules_$mode.txt"
done
python3 - cells.lyrdb > cells_drc.txt 2>&1 <<'EOF' || fail "DRC violations in the cells or no valid report, see cells_drc.txt"
import collections, sys
import xml.etree.ElementTree as ET
report = ET.parse(sys.argv[1]).getroot()
rules = {c.findtext("name") for c in report.find("categories")}
count = collections.Counter(i.findtext("category") for i in report.find("items"))
print(report.findtext("top-cell"), len(rules), "rules", dict(count))
sys.exit(report.findtext("top-cell") != "CELLS" or len(rules) != 133 or bool(count))
EOF

# --- LVS of all cells
[ "$(wc -l < cells.txt)" -eq 135 ] || fail "not 135 cells"
xargs -P "$JOBS" -I{} sh -c 'klayout -b -r "$LVS" -rd input="$GDS" -rd schematic="$CDL" -rd topcell={} -rd report=cells/{}.lvsdb \
    -rd target_netlist=cells/{}.cir > cells/{}.log 2>&1; grep -q "Congratulations" cells/{}.log && echo "{} match" || echo "{} differ"' < cells.txt > cells_lvs.txt || fail "the LVS of the cells stopped"
! grep -v " match$" cells_lvs.txt > mismatches.txt || fail "LVS of the cells $(tr '\n' ' ' < mismatches.txt)"
[ "$(sort -u cells_lvs.txt | wc -l)" -eq 135 ] || fail "LVS did not run on all cells, see cells_lvs.txt"

# --- LVS cases for both decks
export SVT=$PDK_ROOT/ics55/libs.ref/ICsprout55_SC9T_BASIC_SVT PDK_ROOT
mkdir cases/{nangate45,ics55}
python3 "$DIR/lvs_cases.py" nangate45 "$GDS" "$CDL" INV_X1 cases/nangate45 > cases/nangate45.txt || fail "cannot write the LVS cases"
python3 "$DIR/lvs_cases.py" ics55 "$SVT/gds/ICsprout55_9TSVT_basic.gds" "$SVT/cdl/ICsprout55_9TSVT_basic.cdl" INVX1_9TSVT cases/ics55 \
    > cases/ics55.txt || fail "cannot write the LVS cases of ics55"
for pdk in nangate45 ics55; do
    sed "s/^/$pdk /" cases/$pdk.txt
done | xargs -P "$JOBS" -L1 sh -c 'cd cases/$0 || exit 1
    klayout -b -r "$PDK_ROOT/$0/libs.tech/klayout/lvs/$0.lvs" -rd input=$1.gds -rd schematic=$1.cdl ${3:+-rd blackbox_cells=$3} > $1.log 2>&1
    if grep -q "Congratulations" $1.log; then got=match; elif grep -q "Netlists don.t match\|Must-connect subnets" $1.log; then got=differ; else got=error; fi
    echo "$0/$1 $got $2"' > cases.txt || fail "the LVS cases stopped"
[ "$(awk '$2 == $3 { n++ } END { print n + 0 }' cases.txt)" -eq "$(wc -l < cases.txt)" ] || fail "LVS cases, see cases.txt"
[ "$(wc -l < cases.txt)" -eq 36 ] || fail "LVS cases are missing, see cases.txt"

# --- SAK takes the verdict from the report with -W and -J, which must not accept the empty macro
for options in "-W" "-J A,B"; do
    run=sak${options%% *}
    # shellcheck disable=SC2086
    PDK=nangate45 PDKPATH=$PDKPATH STD_CELL_LIBRARY=$LIB sak-lvs.sh -k $options -w "$WORKDIR/$run" \
        -s cases/nangate45/macro.cdl -l cases/nangate45/macro.gds -c BLOCK > "$run.log" 2>&1 && fail "sak-lvs.sh $options accepts an empty macro, see $run.log"
    # Only the KLayout log of this run shows that the deck stopped it, the cases above have the same message.
    grep -rq --include="*.klayout.lvs.log" "^ERROR : RAM has no devices" "$run" || fail "sak-lvs.sh $options did not run the deck, see $run.log"
done

# --- SAK with ics55: the same, and the macro as a black box is compared by its pins
sak_ics55() { # <run> <case> <options>
    PDK=ics55 PDKPATH=$PDK_ROOT/ics55 STD_CELL_LIBRARY=ICsprout55_SC9T_BASIC_SVT sak-lvs.sh -k "${@:3}" -w "$WORKDIR/$1" \
        -s "cases/ics55/$2.cdl" -l "cases/ics55/$2.gds" -c BLOCK > "$1.log" 2>&1
}
for options in "" "-W" "-J A,B"; do
    run=sak_ics55${options%% *}
    # shellcheck disable=SC2086
    sak_ics55 "$run" macro $options && fail "sak-lvs.sh $options accepts an empty macro of ics55, see $run.log"
    grep -rq --include="*.klayout.lvs.log" "^ERROR : RAM has no devices" "$run" || fail "sak-lvs.sh $options did not run the deck of ics55, see $run.log"
    # shellcheck disable=SC2086
    sak_ics55 "${run}_box" box $options --klayout-black-box RAM || fail "sak-lvs.sh $options --klayout-black-box does not match, see ${run}_box.log"
    # shellcheck disable=SC2086
    sak_ics55 "${run}_wrong" box_wrong $options --klayout-black-box RAM
    [ $? -eq 1 ] || fail "sak-lvs.sh $options --klayout-black-box accepts a wrong connection, see ${run}_wrong.log"
done
PDK=nangate45 PDKPATH=$PDKPATH STD_CELL_LIBRARY=$LIB sak-lvs.sh -k --klayout-black-box RAM -w "$WORKDIR/sak_box_nangate45" \
    -s cases/nangate45/macro.cdl -l cases/nangate45/macro.gds -c BLOCK > sak_box_nangate45.log 2>&1
[ $? -eq 3 ] || fail "sak-lvs.sh --klayout-black-box does not stop for nangate45, see sak_box_nangate45.log"

# --- Verilog models, connected by position and with power pins
cat > tb.v <<'EOF'
`timescale 1ns/1ps
module tb;
  reg a = 0, d = 1, rn = 1, ck = 0;
  wire y, q, qn;
  supply1 VDD; supply0 VSS;
`ifdef USE_POWER_PINS
  INV_X1 u1 (a, y, VDD, VSS);
  DFFR_X1 u2 (d, rn, ck, q, qn, VDD, VSS);
`else
  INV_X1 u1 (a, y);
  DFFR_X1 u2 (d, rn, ck, q, qn);
`endif
  initial begin
    #1 rn = 0; #1 if (y !== 1 || q !== 0 || qn !== 1) $fatal(1, "reset");
    #1 rn = 1; #1 ck = 1; #1 if (q !== 1 || qn !== 0) $fatal(1, "clock");
    a = 1; #1 if (y !== 0) $fatal(1, "inverter");
    ck = 0; d = 0; #1 ck = 1'bx; #1 if (q !== 1'bx) $fatal(1, "unknown clock");
    $display("models ok"); $finish;
  end
endmodule
EOF
for defines in "" "-DUSE_POWER_PINS" "-DFUNCTIONAL"; do
    # shellcheck disable=SC2086
    iverilog -g2012 -gspecify $defines -s tb -o tb.vvp tb.v "$REF/verilog/$LIB.v" > iverilog.log 2>&1 && vvp tb.vvp > tb.log 2>&1 \
        && grep -q "models ok" tb.log || fail "Verilog models ($defines), see iverilog.log and tb.log"
done

echo "[INFO] Test <$NAME> passed."
exit 0
