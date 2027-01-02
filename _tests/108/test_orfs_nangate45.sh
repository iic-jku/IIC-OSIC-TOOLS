#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the OpenROAD flow scripts (ORFS) with the nangate45 platform of the PDK:
# RTL to GDS of the design of test 083, which needs the clock-gate, latch and tie
# cells, OpenRCX extraction, KLayout LVS and DRC with the antenna rules.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/108
LOG=$WORKDIR/result_orfs_nangate45.log
STDERR_LOG=$WORKDIR/result_orfs_nangate45.stderr.log
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="ORFS with nangate45"

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

# Results of an earlier run would let make skip steps.
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR/design"
cp "$DIR/config.mk" "$DIR"/../083/{constraint.sdc,mac.v} "$WORKDIR/design/" || fail "cannot copy the design"
# The slow corner does not reach the 4 ns of test 083.
sed -i 's/clk_period 4.0/clk_period 6.0/' "$WORKDIR/design/constraint.sdc"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"

# shellcheck source=/dev/null
source sak-pdk-script.sh nangate45 > /dev/null
[ "$PDK" = "nangate45" ] || fail "sak-pdk did not select nangate45"
# The flow scripts come with the OpenROAD image, the platform with the PDK image. Both have to be of one version.
ORFS_COMMIT=$(cat "$TOOLS/openroad/ORFS_COMMIT")
[[ $ORFS_COMMIT =~ ^[0-9a-f]{40}$ ]] || fail "ORFS_COMMIT is no commit: $ORFS_COMMIT"
PLATFORM=$(awk '$1 == "openroad-flow-scripts" { print $3 }' "$PDKPATH/SOURCES")
[ "$PLATFORM" = "$ORFS_COMMIT" ] || fail "the platform of the PDK is from ORFS ${PLATFORM:-(no entry)}, the flow scripts are from $ORFS_COMMIT"
# The licenses of the scripts and the platform ask for a copy.
for f in LICENSE_BUILD_RUN_SCRIPTS flow/platforms/nangate45/LICENSE; do
    [ -s "$TOOLS/openroad/orfs/$f" ] || fail "$f is missing"
done
[ -f "$PDKPATH/libs.tech/orfs/nangate45/config.mk" ] || fail "the PDK has no ORFS platform"

# The ORFS core of the image links the platform of the PDK.
unset FLOW_HOME WORK_HOME PLATFORM_HOME DESIGN_HOME YOSYS_EXE OPENROAD_EXE OPENSTA_EXE
ORFS=(make -f "$TOOLS/openroad/orfs/flow/Makefile" "DESIGN_CONFIG=$WORKDIR/design/config.mk")

"${ORFS[@]}" > "$LOG" 2> "$STDERR_LOG" || fail "the flow stopped"
grep -q "ERROR" "$LOG" && fail "ERROR in the stdout log"

RESULTS=$WORKDIR/results/nangate45/mac/base
REPORTS=$WORKDIR/reports/nangate45/mac/base
LOGS=$WORKDIR/logs/nangate45/mac/base
[ -s "$RESULTS/6_final.gds" ] || fail "no final GDS"
for cell in CLKGATE DLH LOGIC0 LOGIC1 FA HA; do
    grep -q "^ *${cell}_X[0-9]* " "$RESULTS/6_final.v" || fail "no $cell cell in the netlist"
done

# OpenROAD tells the tap and filler cells by their class: they are in the
# layout, not in the netlist, and do not count for the utilization (1 if they do).
for cell in TAPCELL FILLCELL; do
    grep -q " ${cell}_X[0-9]* " "$RESULTS/6_final.def" || fail "no $cell cell in the layout"
    grep -q "^ *${cell}_X[0-9]* " "$RESULTS/6_final.v" && fail "$cell cells in the netlist"
done
python3 -c 'import json, sys; sys.exit(not 0.3 < json.load(open(sys.argv[1]))["finish__design__instance__utilization"] < 0.9)' "$LOGS/6_report.json" \
    || fail "the utilization counts the fillers"

python3 - "$LOGS" <<'EOF' || fail "timing or routing violations"
import json, sys
route = json.load(open(sys.argv[1] + "/5_2_route.json"))
report = json.load(open(sys.argv[1] + "/6_report.json"))
sys.exit(route["detailedroute__route__drc_errors"] != 0 or report["finish__timing__setup__ws"] < 0 or report["finish__timing__hold__ws"] < -0.01)
EOF
for corner in slow:slow typ:typical fast:fast; do
    grep -q "define_scene ${corner%:*} .*/NangateOpenCellLibrary_${corner#*:}[@.]" "$LOGS/6_report.log" || fail "no timing with the Liberty of corner ${corner%:*}"
done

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
"$TOOLS/yosys/bin/yosys" -p "
    read_liberty -ignore_miss_func $PDKPATH/libs.ref/NangateOpenCellLibrary/lib/NangateOpenCellLibrary_typical.lib.gz; design -stash lib
    read_verilog -icells fa.v; copy gold gate
    techmap -map $PDKPATH/libs.tech/orfs/nangate45/cells_adders.v gate
    select -assert-count 4 gate/t:FA_X1; select -assert-count 12 gate/t:HA_X1
    design -copy-from lib -as FA_X1 FA_X1; design -copy-from lib -as HA_X1 HA_X1
    flatten gate; techmap gold gate; miter -equiv -make_assert -flatten gold gate miter
    sat -verify -prove-asserts -show-ports miter" > "$WORKDIR/adders.log" 2>&1 || fail "the adder mapping, see adders.log"

# ORFS skips the extraction without an error when the platform has no rules.
grep -q "Reading extraction model file .*/nangate45/rcx_patterns.rules" "$LOGS/6_report.log" || fail "the flow did not extract with the nangate45 rules"
grep -q "Worstcase IR drop" "$LOGS/6_report.log" || fail "no IR drop analysis"

# The antenna rules and areas that the install script adds to the LEF. Without
# them repair_antennas does nothing, and nets on metal7 and above violate the
# antenna rules of the deck.
cat > "$WORKDIR/antenna.tcl" <<EOF
read_db $RESULTS/6_final.odb
set db [ord::get_db]
set diode [\$db findMaster ANTENNA_X1]
puts "diode: [\$diode getType]"
puts "rule: [[[\$db getTech] findLayer metal7] hasDefaultAntennaRule]"
puts "violations: [check_antennas]"
EOF
"$TOOLS/openroad/bin/openroad" -exit -no_splash -no_init "$WORKDIR/antenna.tcl" > "$WORKDIR/antenna.log" 2>&1 || fail "the antenna check, see antenna.log"
for line in "diode: CORE_ANTENNACELL" "rule: 1" "violations: 0"; do
    grep -q "^$line$" "$WORKDIR/antenna.log" || fail "no \"$line\" in antenna.log"
done
# The netlist has no antenna diodes, as they are physical cells.
grep -q " ANTENNA_X1 " "$RESULTS/6_final.def" || fail "no antenna diode in the layout"

"${ORFS[@]}" lvs >> "$LOG" 2>> "$STDERR_LOG" || fail "make lvs stopped"
grep -q "Congratulations! Netlists match" "$LOGS/6_lvs.log" || fail "KLayout LVS does not match"

"${ORFS[@]}" drc >> "$LOG" 2>> "$STDERR_LOG" || fail "make drc stopped"
# An empty report of a deck that did not run is not a clean layout.
python3 - "$REPORTS/6_drc.lyrdb" > "$WORKDIR/drc.txt" <<'EOF' || fail "KLayout DRC violations or no valid report, see drc.txt"
import collections, sys
import xml.etree.ElementTree as ET
report = ET.parse(sys.argv[1]).getroot()
rules = {c.findtext("name") for c in report.find("categories")}
count = collections.Counter(i.findtext("category") for i in report.find("items"))
print(report.findtext("top-cell"), len(rules), "rules", dict(count))
sys.exit(report.findtext("top-cell") != "mac" or len(rules) != 133 or "METAL10_ANTENNA" not in rules or bool(count))
EOF

echo "[INFO] Test <$NAME> passed."
exit 0
