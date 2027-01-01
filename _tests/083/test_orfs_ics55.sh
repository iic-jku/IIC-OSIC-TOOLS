#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the OpenROAD flow scripts (ORFS) with the ICS55 platform of the PDK:
# RTL to GDS of a small design that needs the clock-gate, latch and tie cells,
# OpenRCX extraction with the rules of all five corners, KLayout LVS and DRC.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/083
LOG=$WORKDIR/result_orfs_ics55.log
STDERR_LOG=$WORKDIR/result_orfs_ics55.stderr.log
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="ORFS with ics55"

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

mkdir -p "$WORKDIR/design"
cp "$DIR"/{config.mk,constraint.sdc,mac.v} "$WORKDIR/design/" || fail "cannot copy the design"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"

# shellcheck source=/dev/null
source sak-pdk-script.sh ics55 ICsprout55_SC9T_BASIC_SVT > /dev/null
[ "$PDK" = "ics55" ] || fail "sak-pdk did not select ics55"
[ -f "$PDKPATH/libs.tech/orfs/ics55/config.mk" ] || fail "the PDK has no ORFS platform"

# The ORFS core of the image links the platform of the PDK.
unset FLOW_HOME WORK_HOME PLATFORM_HOME YOSYS_EXE OPENROAD_EXE OPENSTA_EXE
ORFS=(make -f "$TOOLS/openroad/orfs/flow/Makefile" "DESIGN_CONFIG=$WORKDIR/design/config.mk")

"${ORFS[@]}" > "$LOG" 2> "$STDERR_LOG" || fail "the flow stopped"
grep -q "ERROR" "$LOG" && fail "ERROR in the stdout log"

RESULTS=$WORKDIR/results/ics55/mac/base
REPORTS=$WORKDIR/reports/ics55/mac/base
LOGS=$WORKDIR/logs/ics55/mac/base
[ -s "$RESULTS/6_final.gds" ] || fail "no final GDS"
for cell in CKGTX LATQX TIEHIX TIELOX ADDFX ADDHX; do
    grep -q "^ *${cell}[0-9P]*_9TSVT " "$RESULTS/6_final.v" || fail "no $cell cell in the netlist"
done

# OpenROAD tells the tap and filler cells by their class: they are in the
# layout, not in the netlist, and do not count for the utilization (1 if they do).
for cell in TAPX FILL; do
    grep -q " ${cell}[0-9]*_9TSVT " "$RESULTS/6_final.def" || fail "no $cell cell in the layout"
    grep -q "^ *${cell}[0-9]*_9TSVT " "$RESULTS/6_final.v" && fail "$cell cells in the netlist"
done
python3 -c 'import json, sys; sys.exit(not 0.3 < json.load(open(sys.argv[1]))["finish__design__instance__utilization"] < 0.9)' "$LOGS/6_report.json" \
    || fail "the utilization counts the fillers"

# The spacing of wide metal (width and parallel run length in nm): the deck
# needs 0.15 um from 0.42 um on and 0.5 um from 1.5 um on, if both reach it.
cat > "$WORKDIR/spacing.tcl" <<'EOF'
read_lef $::env(PDK_ROOT)/ics55/libs.tech/techlef/N551P6M_ecos.lef
set layer [[ord::get_db_tech] findLayer MET2]
set found {}
foreach {width length} {419 419 420 420 1499 1499 1500 1500 1500 419 419 1500} { lappend found [$layer getSpacing $width $length] }
puts "MET2 $found"
exit [expr {$found ne {100 150 150 500 100 100}}]
EOF
"$TOOLS/openroad/bin/openroad" -exit -no_splash -no_init "$WORKDIR/spacing.tcl" > "$WORKDIR/spacing.log" 2>&1 || fail "the spacing table of the tech LEF, see spacing.log"

# The adder mapping against the $fa cell of Yosys, for the full adder and the
# three cases of a constant input
cat > "$WORKDIR/fa.v" <<'EOF'
module gold (input [3:0] a, b, c, output [31:0] y);
    \$fa #(.WIDTH(4)) f (.A(a), .B(b), .C(c), .X(y[3:0]), .Y(y[7:4]));
    \$fa #(.WIDTH(4)) f_a (.A(4'b0), .B(b), .C(c), .X(y[11:8]), .Y(y[15:12]));
    \$fa #(.WIDTH(4)) f_b (.A(a), .B(4'b0), .C(c), .X(y[19:16]), .Y(y[23:20]));
    \$fa #(.WIDTH(4)) f_c (.A(a), .B(b), .C(4'b0), .X(y[27:24]), .Y(y[31:28]));
endmodule
EOF
for vt in SVT HVT LVT; do
    lib=$PDK_ROOT/ics55/libs.ref/ICsprout55_SC9T_BASIC_$vt/lib/ICsprout55_9T${vt}_tt_v1p2_25c_basic_nldm.lib.gz
    "$TOOLS/yosys/bin/yosys" -p "
        read_liberty -ignore_miss_func $lib; design -stash lib
        read_verilog -icells fa.v; copy gold gate
        techmap -map $PDKPATH/libs.tech/orfs/ics55/cells_adders_$vt.v gate
        select -assert-count 4 gate/t:ADDFX1_9T$vt; select -assert-count 12 gate/t:ADDHX1_9T$vt
        design -copy-from lib -as ADDFX1_9T$vt ADDFX1_9T$vt; design -copy-from lib -as ADDHX1_9T$vt ADDHX1_9T$vt
        flatten gate; techmap gold gate; miter -equiv -make_assert -flatten gold gate miter
        sat -verify -prove-asserts -show-ports miter" > "$WORKDIR/adders_$vt.log" 2>&1 || fail "the adder mapping of $vt, see adders_$vt.log"
done

# ORFS skips the extraction without an error when the platform has no rules.
grep -q "Reading extraction model file .*/ics55_typ.rules" "$LOGS/6_report.log" || fail "the flow did not extract with the ics55 rules"
grep -q "Worstcase IR drop" "$LOGS/6_report.log" || fail "no IR drop analysis"

# Without the antenna cell class, repair_antennas finds no diode.
cat > "$WORKDIR/rcx.tcl" <<EOF
read_db $RESULTS/6_final.odb
puts "diode class: [[[ord::get_db] findMaster ANTENNAX1_9TSVT] getType]"
define_process_corner -ext_model_index 0 X
set_extraction_rules_file \$::env(RULES)
extract_parasitics
write_spef \$::env(SPEF)
EOF

# Total capacitance (pF) and wire resistance (Ohm) of each corner
for corner in typ cbest cworst rcbest rcworst; do
    RULES=$PDKPATH/libs.tech/openrcx/ics55_$corner.rules SPEF=$WORKDIR/$corner.spef \
        "$TOOLS/openroad/bin/openroad" -exit -no_init "$WORKDIR/rcx.tcl" > "$WORKDIR/rcx_$corner.log" 2>&1 || fail "extraction with ics55_$corner.rules"
    awk -v corner="$corner" '
        /^\*D_NET/ { c += $3 }
        /^\*RES/ { res = 1; next }
        /^\*END/ { res = 0 }
        res && NF == 4 { r += $4 }
        END { print corner, c, r }' "$WORKDIR/$corner.spef"
done > "$WORKDIR/corners.txt"
grep -q "diode class: CORE_ANTENNACELL" "$WORKDIR/rcx_typ.log" || fail "ANTENNAX1 is not an antenna cell"
# The C corners bound the capacitance, the RC corners have the resistance
# opposite to it.
awk '{ c[$1] = $2; r[$1] = $3 }
    END { exit !(c["cbest"] > 0 && c["cbest"] < c["rcworst"] && c["rcworst"] < c["typ"] && c["typ"] < c["rcbest"] && c["rcbest"] < c["cworst"] \
        && r["rcbest"] > 0 && r["rcbest"] < r["typ"] && r["typ"] < r["rcworst"]) }' "$WORKDIR/corners.txt" \
    || fail "the RCX corners are not in order, see corners.txt"

"${ORFS[@]}" lvs >> "$LOG" 2>> "$STDERR_LOG" || fail "make lvs stopped"
grep -q "Congratulations! Netlists match" "$LOGS/6_lvs.log" || fail "KLayout LVS does not match"

# Four processes also on a machine with fewer CPUs
"${ORFS[@]}" NUM_CORES=4 drc >> "$LOG" 2>> "$STDERR_LOG" || fail "make drc stopped"
grep -q "rules in 4 processes" "$LOGS/6_drc.log" || fail "KLayout DRC did not run in 4 processes"
# Clean only with the spacing rules that the install script adds to the tech LEF
# and the obstructions beside the dense line ends of the cells.
# $1 report, $2 log, $3 lowest number of rules: all rules ran, and the report has all of them and no item
clean_drc() {
    python3 - "$@" <<'EOF'
import collections, re, sys
import xml.etree.ElementTree as ET
report = ET.parse(sys.argv[1]).getroot()
done = re.search(r"\b(\d+) rules executed, 0 failed", open(sys.argv[2]).read())
rules = len(report.find("categories"))
count = collections.Counter(i.findtext("category") for i in report.find("items"))
print(report.findtext("top-cell"), done and done.group(0), rules, "in the report", dict(count))
sys.exit(report.findtext("top-cell") != "mac" or not done or int(done.group(1)) != rules or rules < int(sys.argv[3]) or bool(count))
EOF
}
clean_drc "$REPORTS/6_drc.lyrdb" "$LOGS/6_drc.log" 600 > "$WORKDIR/drc.txt" 2>&1 || fail "KLayout DRC violations or an incomplete run, see drc.txt"

# The antenna deck, which lost 10 rules without an error status with jobs=<n>
klayout -b -r "$PDK_ROOT/ics55/libs.tech/klayout/drc/ics55_antenna.drc" -rd input="$RESULTS/6_final.gds" -rd topcell=mac \
    -rd report="$WORKDIR/antenna.lyrdb" -rd jobs=4 > "$WORKDIR/antenna.log" 2>&1 || fail "the antenna deck stopped, see antenna.log"
clean_drc "$WORKDIR/antenna.lyrdb" "$WORKDIR/antenna.log" 28 > "$WORKDIR/antenna.txt" 2>&1 || fail "antenna violations or an incomplete run, see antenna.txt"

echo "[INFO] Test <$NAME> passed."
exit 0
