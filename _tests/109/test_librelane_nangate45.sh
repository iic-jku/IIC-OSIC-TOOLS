#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the digital-only nangate45 PDK: LibreLane on the counter of test 059 with OpenRCX
# extraction, post-PnR STA and the IR drop report, then KLayout DRC
# and the KLayout LVS deck on the result through sak-drc and sak-lvs. The LVS
# has to match the netlist of the design and must not match a netlist with
# one connection changed.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/109
LOG=$WORKDIR/result_ll_nangate45.log
STDERR_LOG=$WORKDIR/result_ll_nangate45.stderr.log
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="LibreLane, KLayout DRC and LVS with nangate45"

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

command -v librelane >/dev/null 2>&1 || fail "LibreLane is not installed"

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
cp "$DIR/counter.json" "$DIR"/../059/{counter.v,pin_order.cfg} "$WORKDIR/" || fail "cannot copy the design"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"

# shellcheck source=/dev/null
source sak-pdk-script.sh nangate45 > /dev/null
[ "$PDK" = "nangate45" ] || fail "sak-pdk did not select nangate45"

# The config removes the Magic and Netgen steps, which nangate45 cannot run.
librelane --manual-pdk "$WORKDIR/counter.json" > "$LOG" 2> "$STDERR_LOG"
LL_RC=$?
[ "$LL_RC" -eq 0 ] || fail "librelane exited with $LL_RC"
grep -q "ERROR" "$LOG" && fail "ERROR in the stdout log"
grep -q "Traceback (most recent call last)" "$STDERR_LOG" && fail "Python traceback in the stderr log"
FINAL=$(find "$WORKDIR/runs" -maxdepth 2 -type d -name final -print -quit 2>/dev/null)
[ -n "$FINAL" ] && [ -f "$FINAL/metrics.json" ] || fail "the flow produced no final/metrics.json"
# The SPEF holds extracted resistances and coupling capacitances.
SPEF=$(find "$FINAL/spef" -name "*.spef" -print -quit 2>/dev/null)
[ -n "$SPEF" ] && grep -q '^\*RES' "$SPEF" && awk '/^\*CAP/ { c = 1; next } /^\*(RES|END)/ { c = 0 } c && NF == 4 { n++ } END { exit !n }' "$SPEF" \
    || fail "no extracted parasitics in final/spef"
# KLayout.DRC ran with nangate45.drc and wrote a report. The flow stops for
# violations.
find "$WORKDIR/runs" -path "*klayout-drc/reports/drc.klayout.lyrdb" | grep -q . || fail "no KLayout DRC report of the flow"

# Timing in every corner and the IR drop come from the extracted layout.
python3 - "$FINAL/metrics.json" <<'EOF' || fail "timing or IR drop are missing or bad in metrics.json"
import json, sys
m = json.load(open(sys.argv[1]))
for corner in ("nom_ss_125C_0v95", "nom_tt_025C_1v10", "nom_ff_000C_1v25"):
    for kind in ("setup", "hold"):
        assert m[f"timing__{kind}__ws__corner:{corner}"] >= 0, (corner, kind)
assert 0 < m["ir__drop__worst"] < 0.1
EOF

cp "$FINAL/gds/counter.gds" "$WORKDIR/counter.gds" || fail "no GDS"

# There is no Magic technology, so the default engine refuses the PDK (6).
for tool in sak-drc.sh sak-lvs.sh sak-pex.sh; do
    $tool -w "$WORKDIR/magic" counter > "$WORKDIR/$tool-magic.log" 2>&1
    RC=$?
    [ "$RC" -eq 6 ] || fail "$tool with Magic exited with $RC instead of 6"
done

# sak-drc runs nangate45.drc directly.
sak-drc.sh -k -w "$WORKDIR/drc" counter > "$WORKDIR/sak-drc.log" 2>&1
DRC_RC=$?
[ "$DRC_RC" -eq 0 ] || fail "sak-drc exited with $DRC_RC, expected a clean layout (0)"

# CDL of the routed design, with the standard-cell CDL appended
CELL_CDL="$PDKPATH/libs.ref/$STD_CELL_LIBRARY/cdl/NangateOpenCellLibrary.cdl"
printf 'read_db %s\nwrite_cdl -masters %s %s\n' "$FINAL/odb/counter.odb" "$CELL_CDL" "$WORKDIR/counter_top.cdl" > "$WORKDIR/write_cdl.tcl"
openroad -exit -no_init "$WORKDIR/write_cdl.tcl" > "$WORKDIR/write_cdl.log" 2>&1 || fail "OpenROAD write_cdl failed"
cat "$WORKDIR/counter_top.cdl" "$CELL_CDL" > "$WORKDIR/counter.cdl"

sak-lvs.sh -k -w "$WORKDIR/lvs" -s "$WORKDIR/counter.cdl" -l "$WORKDIR/counter.gds" -c counter > "$WORKDIR/sak-lvs.log" 2>&1 \
    || fail "KLayout LVS does not match"

# Swap the two inputs of the first AND2 instance, which LVS has to catch.
awk '!done && /^X.* AND2_X[0-9]+$/ { t = $2; $2 = $3; $3 = t; done = 1 } { print }' \
    "$WORKDIR/counter.cdl" > "$WORKDIR/counter_bad.cdl"
cmp -s "$WORKDIR/counter.cdl" "$WORKDIR/counter_bad.cdl" && fail "no AND2 instance to change for the negative check"
sak-lvs.sh -k -w "$WORKDIR/lvs_bad" -s "$WORKDIR/counter_bad.cdl" -l "$WORKDIR/counter.gds" -c counter > "$WORKDIR/sak-lvs-bad.log" 2>&1
BAD_RC=$?
# 1 is a mismatch, everything else is a failed run
[ "$BAD_RC" -eq 1 ] || fail "KLayout LVS of the changed netlist exited with $BAD_RC, expected a mismatch (1)"

echo "[INFO] Test <$NAME> passed."
exit 0
