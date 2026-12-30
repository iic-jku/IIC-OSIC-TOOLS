#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the digital PDKs nangate45 and ics55 (all three threshold voltages) with
# every logic cell at once: ORFS places and routes one instance of each cell,
# the result has to pass KLayout LVS and DRC. This finds cells whose pins the
# router cannot reach, or that violate a rule next to other cells.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/111
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="All cells of nangate45 and ics55 in a block"

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

# run <name> <PDK> <library> <number of cells> <number of DRC rules> [<setting for the ORFS platform>]
run() {
    local dir=$WORKDIR/$1 pdk=$2 library=$3 cells=$4 rules=$5 orfs result
    mkdir -p "$dir" && cd "$dir" || return 1
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$pdk" "$library" > /dev/null
    [ "$PDK" = "$pdk" ] && [ "$STD_CELL_LIBRARY" = "$library" ] || { echo "sak-pdk did not select $library"; return 1; }
    python3 "$DIR/all_cells.py" write "$pdk" "$PDKPATH/libs.ref/$library" . || { echo "no netlist"; return 1; }
    [ "$(wc -l < cells.txt)" -eq "$cells" ] || { echo "$(wc -l < cells.txt) cells instead of $cells"; return 1; }
    cat > config.mk <<EOF
export DESIGN_NAME = all_cells
export PLATFORM = $pdk
export SYNTH_NETLIST_FILES = $dir/all_cells.v
export VERILOG_FILES = $dir/all_cells.v
export SDC_FILE = $dir/constraint.sdc
export CORE_UTILIZATION = 15
export GPL_TIMING_DRIVEN = 0
export SKIP_CTS_REPAIR_TIMING = 1
export SKIP_INCREMENTAL_REPAIR = 1
export POST_RESIZE_TCL = $dir/post_resize.tcl
$6
EOF
    unset FLOW_HOME WORK_HOME PLATFORM_HOME DESIGN_HOME YOSYS_EXE OPENROAD_EXE OPENSTA_EXE
    orfs=(make -f "$TOOLS/openroad/orfs/flow/Makefile" "DESIGN_CONFIG=$dir/config.mk")
    result=$pdk/all_cells/base
    "${orfs[@]}" > flow.log 2>&1 || { echo "the flow stopped, see flow.log"; return 1; }
    python3 "$DIR/all_cells.py" check . "results/$result/6_final.v" > check.txt || { echo "cells are not in the netlist, see check.txt"; return 1; }
    "${orfs[@]}" lvs > lvs.log 2>&1 && grep -q "Congratulations! Netlists match" "logs/$result/6_lvs.log" \
        || { echo "LVS does not match, see logs/$result/6_lvs.log"; return 1; }
    "${orfs[@]}" drc > drc.log 2>&1 || { echo "make drc stopped, see drc.log"; return 1; }
    python3 - "reports/$result/6_drc.lyrdb" "$rules" "$pdk" "logs/$result/6_drc.log" > drc.txt 2>&1 <<'EOF' || { echo "DRC violations or an incomplete run, see drc.txt"; return 1; }
import collections, re, sys
import xml.etree.ElementTree as ET
report = ET.parse(sys.argv[1]).getroot()
rules = {c.findtext("name") for c in report.find("categories")}
count = collections.Counter(i.findtext("category") for i in report.find("items"))
print(report.findtext("top-cell"), len(rules), "rules", dict(count))
# The deck of ics55 goes on after a rule that stops with an error.
if sys.argv[3] == "ics55":
    done = re.search(r"\b(\d+) rules executed, 0 failed", open(sys.argv[4]).read())
    if not done or int(done.group(1)) != len(rules):
        sys.exit("not all rules were executed")
sys.exit(report.findtext("top-cell") != "all_cells" or len(rules) < int(sys.argv[2]) or bool(count))
EOF
    echo "passed"
}

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR" || fail "cannot create $WORKDIR"
ABSOLUTE="$(cd "$WORKDIR" && pwd)" || fail "cannot enter $WORKDIR"
WORKDIR=$ABSOLUTE
run nangate45 nangate45 NangateOpenCellLibrary 127 133 > "$WORKDIR/nangate45.txt" 2>&1 &
for vt in SVT HVT LVT; do
    run "ics55_$vt" ics55 "ICsprout55_SC9T_BASIC_$vt" 639 600 "export ICS55_VT = $vt" > "$WORKDIR/ics55_$vt.txt" 2>&1 &
done
wait
for block in nangate45 ics55_SVT ics55_HVT ics55_LVT; do
    [ "$(tail -1 "$WORKDIR/$block.txt")" = "passed" ] || fail "$block: $(tail -1 "$WORKDIR/$block.txt")"
done

echo "[INFO] Test <$NAME> passed."
exit 0
