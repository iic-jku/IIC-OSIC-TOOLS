#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the core of OpenROAD-flow-scripts (ORFS) in the image: RTL to GDS and
# KLayout DRC of the design of test 83 with the Nangate45 platform, without any
# setting, clone or download.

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
ORFS_HOME=$TOOLS/openroad/orfs

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

# Results of an earlier run would let make skip steps.
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR/design"
cp "$DIR/config.mk" "$DIR"/../83/{constraint.sdc,mac.v} "$WORKDIR/design/" || fail "cannot copy the design"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"

# The flow scripts and the clone that KNOWN_ISSUES.md describes are one version.
grep -q "^openroad-flow-scripts $(cat "$TOOLS/openroad/ORFS_COMMIT")$" "$TOOLS/openroad/SOURCES" || fail "ORFS_COMMIT is not the installed version"
# The licenses of the scripts, the platform and its DRC deck ask for a copy.
for f in LICENSE_BUILD_RUN_SCRIPTS flow/platforms/nangate45/LICENSE flow/platforms/nangate45/drc/LICENSE; do
    [ -s "$ORFS_HOME/$f" ] || fail "$f is missing"
done

unset FLOW_HOME WORK_HOME PLATFORM_HOME DESIGN_HOME YOSYS_EXE OPENROAD_EXE OPENSTA_EXE
# For a clean KLayout DRC: the tech LEF has no antenna rules, so nets on metal7
# and above can violate those of the deck, and config.mk does not use the
# clock-gate cells, which have contact violations of their own. The platform
# overwrites a MAX_ROUTING_LAYER of config.mk.
ORFS=(make -f "$ORFS_HOME/flow/Makefile" "DESIGN_CONFIG=$WORKDIR/design/config.mk" MAX_ROUTING_LAYER=metal6)

"${ORFS[@]}" > "$LOG" 2> "$STDERR_LOG" || fail "the flow stopped"
grep -q "ERROR" "$LOG" && fail "ERROR in the stdout log"
[ -s results/nangate45/mac/base/6_final.gds ] || fail "no final GDS"
grep -q "_X[0-9]* " results/nangate45/mac/base/6_final.v || fail "no Nangate45 cell in the netlist"
python3 - logs/nangate45/mac/base <<'EOF' || fail "timing or routing violations"
import json, sys
route = json.load(open(sys.argv[1] + "/5_2_route.json"))
report = json.load(open(sys.argv[1] + "/6_report.json"))
sys.exit(route["detailedroute__route__drc_errors"] != 0 or report["finish__timing__setup__ws"] < 0 or report["finish__timing__hold__ws"] < 0
         or report["finish__design__instance__count__stdcell"] < 100)
EOF

"${ORFS[@]}" drc >> "$LOG" 2>> "$STDERR_LOG" || fail "make drc stopped"
# An empty report of a deck that did not run is not a clean layout.
python3 - reports/nangate45/mac/base/6_drc.lyrdb <<'EOF' || fail "KLayout DRC violations or no valid report"
import sys
import xml.etree.ElementTree as ET
report = ET.parse(sys.argv[1]).getroot()
rules = {c.findtext("name") for c in report.find("categories")}
print(report.findtext("top-cell"), len(rules), "rules", len(report.find("items")), "violations")
# The deck of the installed ORFS version has 129 rules.
sys.exit(report.findtext("top-cell") != "mac" or len(rules) != 129 or "METAL1.1" not in rules or "METAL6_ANTENNA" not in rules
         or len(report.find("items")) != 0)
EOF

echo "[INFO] Test <$NAME> passed."
exit 0
