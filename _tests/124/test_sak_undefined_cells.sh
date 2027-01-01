#!/bin/bash
# SPDX-FileCopyrightText: 2027 Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-drc, sak-lvs and sak-pex stop when a GDS uses a cell that it does not define. KLayout, gdscheck, DaVinci
# and kpex take such a cell for an empty one, so the inverter of test 023 with one of them would be clean and match.
# Set SAK_DIR=<path> to test a not-yet-installed version of the scripts.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DATA="$(cd "$(dirname "${BASH_SOURCE[0]}")/../023" && pwd)"
TMP=${RUNS_DIR}/${RAND}/124
mkdir -p "$TMP"
cd "$TMP" || exit 1
SAK_DIR=${SAK_DIR:-$(dirname "$(command -v sak-drc.py)")}
CELL=sg13g2_inv_1
ERROR=0
COUNT=0

fail() {
    echo "[ERROR] $1"
    [ -n "$DEBUG" ] && cat "$OUT.log"
    ERROR=1
}

# run <expected exit> <text in the output, or none> <command> <option>...
run() {
    local want=$1 text=$2 tool=$3 rc
    shift 3
    COUNT=$((COUNT + 1))
    OUT=out_$COUNT
    "$SAK_DIR/$tool.py" -w "$OUT" "$@" > "$OUT.log" 2>&1
    rc=$?
    [ $rc -eq "$want" ] || fail "$tool.py $*: exit code $rc, expected $want"
    [ "$text" = none ] || grep -qF -- "$text" "$OUT.log" || fail "$tool.py $* does not print <$text>"
}

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1

# full: the inverter with the subcell "outer", which holds the cells "part" and "nothing", and a second top cell with the cell "other"
# undefined: the same without the definition of "part", library: without the definition of "other"
cat > make_gds.py <<'EOF'
import os
import sys

import klayout.db as kdb

gds, cell = sys.argv[1:]
ly = kdb.Layout()
ly.read(gds)


def place(parent, name, size):
    """A new cell in ``parent``, with a Metal1 square if it has a size."""
    new = ly.create_cell(name)
    if size:
        new.shapes(ly.layer(8, 0)).insert(kdb.Box(0, 0, size, size))
    parent.insert(kdb.CellInstArray(new.cell_index(), kdb.Trans(5000, 0)))
    return new


outer = place(ly.cell(cell), "outer", 0)
place(outer, "part", 1000)
place(outer, "nothing", 0)
second = ly.create_cell("second")
place(second, "other", 1000)


def write(folder, lost=None):
    """Write the layout. The definition of the cell ``lost`` gets another name, its instances keep the name."""
    os.makedirs(folder)
    path = f"{folder}/{cell}.gds"
    options = kdb.SaveLayoutOptions()
    options.clear_cells()
    options.add_cell(ly.cell(cell).cell_index())
    if lost == "other":
        options.add_cell(second.cell_index())
    ly.write(path, options)
    if lost:
        with open(path, "rb") as fh:
            data = fh.read()
        raw = lost.encode() + b"\0" * (len(lost) % 2)
        record = (len(raw) + 4).to_bytes(2, "big") + b"\x06\x06"
        assert data.count(record + raw) == 1
        with open(path, "wb") as fh:
            fh.write(data.replace(record + raw, record + b"Z" * len(raw)))


write("full")
write("undefined", "part")
write("library", "other")
EOF
python3 make_gds.py "$DATA/ihp-sg13g2/$CELL.gds" "$CELL" > make_gds.log 2>&1 || { echo "[ERROR] make_gds.py failed, see $TMP/make_gds.log."; exit 1; }
gzip -k "undefined/$CELL.gds"
cp "undefined/$CELL.gds" undefined/renamed.gds

GDS=undefined/$CELL.gds
LVS=(-s "$DATA/ihp-sg13g2/$CELL.cdl" -c "$CELL")
TEXT="does not define, so there is no result: part!"
run 7 "$TEXT" sak-drc -k "$GDS"
run 7 "$TEXT" sak-drc -g "$GDS"
run 7 "$TEXT" sak-drc -i "$GDS"
run 7 "$TEXT" sak-drc -b "$GDS"
run 7 "$TEXT" sak-drc -g "$GDS.gz"
run 7 "$TEXT" sak-drc -k "$GDS.gz"
find . -name '*.drctmp.gds' | grep -q . && fail "sak-drc.py leaves the unpacked layout"
run 5 "$TEXT" sak-lvs -k "${LVS[@]}" -l "$GDS"
run 1 "$TEXT" sak-pex -k "$GDS"
# the sky130 decks check the top cell of the file also if the file has another name
run 7 "$TEXT" sak-drc -k undefined/renamed.gds

# an empty cell is defined, and a cell that only another top cell uses does not count
for layout in full library; do
    run 0 none sak-drc -g "$layout/$CELL.gds"
done
run 0 none sak-lvs -k "${LVS[@]}" -l "full/$CELL.gds"

if [ $ERROR -eq 0 ]; then
    echo "[INFO] Test <sak-drc, sak-lvs and sak-pex with undefined cells> passed."
    exit 0
else
    echo "[ERROR] Test <sak-drc, sak-lvs and sak-pex with undefined cells> FAILED."
    exit 1
fi
