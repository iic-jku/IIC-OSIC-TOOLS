#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the IO library of the ICS55 PDK: the LibreLane Chip flow on a counter
# with a pad ring, bond pads and a power grid that is connected to the supply
# pads, with KLayout DRC. Then KLayout LVS with the IO cells as black boxes, which
# has to match and must not match with one connection at a pad or the name of a pad
# pin changed.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/112
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="LibreLane chip flow with the IO cells of ics55"

fail() {
    echo "[ERROR] Test <$NAME> FAILED ($1). Check the logs in <$WORKDIR>."
    exit 1
}

command -v librelane >/dev/null 2>&1 || fail "LibreLane is not installed"

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR" || fail "cannot create $WORKDIR"
ABSOLUTE="$(cd "$WORKDIR" && pwd)" || fail "cannot enter $WORKDIR"
WORKDIR=$ABSOLUTE
LOG=$WORKDIR/result_ll_ics55_chip.log
STDERR_LOG=$WORKDIR/result_ll_ics55_chip.stderr.log
cp "$DIR"/chip.* "$WORKDIR"
cd "$WORKDIR" || fail "cannot enter $WORKDIR"

# shellcheck source=/dev/null
source sak-pdk-script.sh ics55 ICsprout55_SC9T_BASIC_SVT > /dev/null
[ "$PDK" = "ics55" ] || fail "sak-pdk did not select ics55"

# The config removes the Magic and Netgen steps, which ics55 cannot run.
librelane --manual-pdk "$WORKDIR/chip.json" > "$LOG" 2> "$STDERR_LOG"
LL_RC=$?
[ "$LL_RC" -eq 0 ] || fail "librelane exited with $LL_RC"
grep -q "Traceback (most recent call last)" "$STDERR_LOG" && fail "Python traceback in the stderr log"
FINAL=$(find "$WORKDIR/runs" -maxdepth 2 -type d -name final -print -quit 2>/dev/null)
[ -n "$FINAL" ] || fail "the flow produced no final views"
python3 - "$FINAL/metrics.json" <<'EOF' || fail "wrong metrics"
import json, sys
metrics = json.load(open(sys.argv[1]))
zero = ("design__power_grid_violation__count", "route__drc_errors", "klayout__drc_error__count", "design__critical_disconnected_pin__count",
        "timing__setup_vio__count", "timing__hold_vio__count", "route__antenna_violation__count")
wrong = [f"{name} is {metrics.get(name)}" for name in zero if metrics.get(name) != 0]
print(*wrong, sep="\n")
sys.exit(1 if wrong else 0)
EOF
DRC_DIR=$(find "$WORKDIR/runs" -maxdepth 2 -type d -name "*-klayout-drc" -print -quit)
grep -q "SVRF: 629 rules executed, 0 failed" "$DRC_DIR/klayout-drc.log" || fail "KLayout DRC did not execute all rules"

# CDL of the routed chip with the cells. The corner, fillers and bond pads are
# metal only and have no netlist, so they get an empty one.
IO=$PDKPATH/libs.ref/ICsprout_55LLULP1225_IO_0901
CELL_CDL=$PDKPATH/libs.ref/$STD_CELL_LIBRARY/cdl/ICsprout55_9TSVT_basic.cdl
IO_CDL=$IO/cdl/IC055L_GPIO3P3V_CDG.cdl
awk '$1 == "MACRO" && $2 ~ /^(PCORNER|PFILL|PAD_)/ { print ".SUBCKT " $2 "\n.ENDS" }' "$IO"/lef/*.lef > empty.cdl
printf 'read_db %s\nwrite_cdl -masters {%s %s %s} chip_top.cdl\n' "$FINAL/odb/chip.odb" "$CELL_CDL" "$IO_CDL" empty.cdl > write_cdl.tcl
openroad -exit -no_init write_cdl.tcl > write_cdl.log 2>&1 || fail "OpenROAD write_cdl failed"
# The IO netlist includes this file
cp "$IO/cdl/subckt.sp" .
cat chip_top.cdl "$CELL_CDL" "$IO_CDL" empty.cdl > chip.cdl
# Swap the first two pins of a pad (output data and input data), which LVS has to catch.
awk '/^\+/ { l = l " " substr($0, 2); next } { if (NR > 1) print l; l = $0 } END { print l }' chip_top.cdl \
    | awk '!done && /^X.* PDBSDU$/ { t = $2; $2 = $3; $3 = t; done = 1 } { print }' > chip_bad.cdl
cat "$CELL_CDL" "$IO_CDL" empty.cdl >> chip_bad.cdl

# Give the pin IE of the layout of this pad another name, which LVS has to catch as well.
python3 - "$FINAL/gds/chip.gds" chip_pin.gds <<'EOF' || fail "cannot rename a pin in the layout"
import sys
import klayout.db as db
layout = db.Layout()
layout.read(sys.argv[1])
pad = layout.cell("PDBSDU")
count = 0
for index in [pad.cell_index(), *pad.called_cells()]:
    for layer in layout.layer_indexes():
        for shape in layout.cell(index).shapes(layer).each(db.Shapes.STexts):
            if shape.text_string == "IE":
                shape.text_string = "TEST"
                count += 1
layout.write(sys.argv[2])
sys.exit(count == 0)
EOF

# The same expression as in the DRC of the flow
BOXES=$(python3 -c 'import json; print(json.load(open("chip.json"))["KLAYOUT_DRC_DEFINES"]["blackbox_cells"])')
# lvs <name> <layout> <schematic>
lvs() {
    klayout -b -r "$PDKPATH/libs.tech/klayout/lvs/ics55.lvs" -rd input="$2" -rd topcell=chip -rd schematic="$3" \
        -rd report="$1.lvsdb" -rd target_netlist="$1.cir" -rd "blackbox_cells=$BOXES" > "lvs_$1.log" 2>&1
}
lvs chip "$FINAL/gds/chip.gds" chip.cdl & PIDS=($!)
lvs chip_bad "$FINAL/gds/chip.gds" chip_bad.cdl & PIDS+=($!)
lvs chip_pin chip_pin.gds chip.cdl & PIDS+=($!)
for pid in "${PIDS[@]}"; do
    wait "$pid" || fail "an LVS run stopped, see lvs_*.log"
done
grep -q "Congratulations! Netlists match" lvs_chip.log || fail "KLayout LVS does not match, see lvs_chip.log"
[ "$(grep -c "^Black box: " lvs_chip.log)" -eq 6 ] || fail "not all pads are black boxes, see lvs_chip.log"
grep -q "ERROR : Netlists don't match" lvs_chip_bad.log || fail "KLayout LVS accepts swapped pins of a pad, see lvs_chip_bad.log"
grep -q "ERROR : The pins of the black box PDBSDU differ" lvs_chip_pin.log && grep -q "ERROR : Netlists don't match" lvs_chip_pin.log \
    || fail "KLayout LVS accepts a wrong pin name of a pad, see lvs_chip_pin.log"
# The reports have to say the same as the logs.
python3 - <<'EOF' || fail "an LVS report has another result than the log"
import sys
import klayout.db as db
Status = db.NetlistCrossReference
wrong = 0
for name, expected in (("chip", True), ("chip_bad", False), ("chip_pin", False)):
    report = db.LayoutVsSchematic()
    report.read(f"{name}.lvsdb")
    pairs = [pair.status() for pair in report.xref().each_circuit_pair()]
    match = bool(pairs) and all(status in (Status.Match, Status.MatchWithWarning) for status in pairs)
    print(name, "matches" if match else "does not match")
    wrong += match != expected
sys.exit(wrong > 0)
EOF

echo "[INFO] Test <$NAME> passed."
exit 0
