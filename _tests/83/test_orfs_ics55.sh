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
WORKDIR=${RUNS_DIR}/${RAND}/83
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

git clone --quiet --filter=blob:none --no-checkout https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git orfs > /dev/null 2>&1 \
    || fail "cannot clone ORFS"
git -C orfs checkout --quiet "$(cat "$TOOLS/openroad/ORFS_COMMIT")" > /dev/null 2>&1 || fail "cannot check out ORFS_COMMIT"

export YOSYS_EXE=$TOOLS/yosys/bin/yosys
export OPENROAD_EXE=$TOOLS/openroad/bin/openroad
export OPENSTA_EXE=$TOOLS/openroad/bin/sta
export FLOW_HOME=$WORKDIR/orfs/flow
export PLATFORM_HOME=$PDKPATH/libs.tech/orfs
export DESIGN_CONFIG=$WORKDIR/design/config.mk

cd "$FLOW_HOME" || fail "no flow directory in ORFS"
make > "$LOG" 2> "$STDERR_LOG" || fail "the flow stopped"
grep -q "ERROR" "$LOG" && fail "ERROR in the stdout log"

RESULTS=$FLOW_HOME/results/ics55/mac/base
REPORTS=$FLOW_HOME/reports/ics55/mac/base
LOGS=$FLOW_HOME/logs/ics55/mac/base
[ -s "$RESULTS/6_final.gds" ] || fail "no final GDS"
for cell in CKGTX LATQX TIEHIX TIELOX TAPX FILL; do
    grep -q "^ *${cell}[0-9P]*_9TSVT " "$RESULTS/6_final.v" || fail "no $cell cell in the netlist"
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
        "$OPENROAD_EXE" -exit -no_init "$WORKDIR/rcx.tcl" > "$WORKDIR/rcx_$corner.log" 2>&1 || fail "extraction with ics55_$corner.rules"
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

make lvs >> "$LOG" 2>> "$STDERR_LOG" || fail "make lvs stopped"
grep -q "Congratulations! Netlists match" "$LOGS/6_lvs.log" || fail "KLayout LVS does not match"

# The routed block has known violations (see the README.md of the PDK), so only
# the run itself is checked.
make drc >> "$LOG" 2>> "$STDERR_LOG" || fail "make drc stopped"
grep -q "rules executed, 0 failed" "$LOGS/6_drc.log" || fail "KLayout DRC did not run all rules"
[ -s "$REPORTS/6_drc.lyrdb" ] || fail "no KLayout DRC report"

echo "[INFO] Test <$NAME> passed."
exit 0
