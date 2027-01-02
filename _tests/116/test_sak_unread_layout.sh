#!/bin/bash
# SPDX-FileCopyrightText: 2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sak-drc, sak-lvs and sak-pex stop without a result if Magic does not
# read all of the layout. Magic only writes a message and goes on, so a layout
# with a missing subcell was reported clean.
#
# The layout is the inverter of test 023 with a subcell that holds a piece of
# Metal2 and changes no result. So every incomplete variant would pass if the
# commands did not notice it, and the complete variants have to pass.
#
# Set SAK_DIR=<dir> to test not-yet-installed versions of the scripts.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA=$DIR/../023
TMP=${RUNS_DIR}/${RAND}/116
LOG=$TMP/sak_unread_layout.log
mkdir -p "$TMP"
: > "$LOG"

SAK_DIR=${SAK_DIR:-$(dirname "$(command -v sak-drc.py)")}
CELL=sg13g2_inv_1
FAILED=0
COUNT=0

fail() {
    echo "[ERROR] $*"
    FAILED=1
}

# run <drc|lvs|pex> <expected exit code> <layout> [<text that the output has to contain>]
run() {
    local tool=$1 want=$2 layout=$3 text=$4 rc out
    COUNT=$((COUNT+1))
    out=$TMP/out_$COUNT
    case $tool in
        drc) "$SAK_DIR/sak-drc.py" -m -w "$out" "$layout" ;;
        lvs) "$SAK_DIR/sak-lvs.py" -m -w "$out" -s "$DATA/ihp-sg13g2/$CELL.spice" -l "$layout" -c "$CELL" ;;
        pex) "$SAK_DIR/sak-pex.py" -w "$out" "$layout" ;;
    esac > "$out.log" 2>&1 < /dev/null
    rc=$?
    { echo "==== $tool $layout: exit $rc, expected $want"; cat "$out.log"; } >> "$LOG"
    [ $rc -eq "$want" ] || fail "sak-$tool.py of <${layout#"$TMP"/}> ended with exit $rc, expected $want."
    if [ -n "$text" ] && ! grep -qF -- "$text" "$out.log"; then
        fail "sak-$tool.py of <${layout#"$TMP"/}> does not print <$text>."
    fi
    if [ -z "$text" ] && grep -q "does not define all its cells" "$out.log"; then
        fail "sak-$tool.py of <${layout#"$TMP"/}> reports an undefined cell."
    fi
    # a report or netlist of an incomplete layout would be taken for a result
    if [ "$want" -ne 0 ] && find "$out" -name '*.magic.drc.rpt' -o -name '*.lvs.out' -o -name '*.pex.spice*' | grep -q .; then
        fail "sak-$tool.py of <${layout#"$TMP"/}> left a result."
    fi
}

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1

# the complete layout: the inverter with the subcell "part"
make_layout() {
    mkdir -p "$1"
    sed 's/^<< end >>$/use part part_0\ntransform 1 0 0 0 1 0\nbox 0 0 60 60\n<< end >>/' "$DATA/ihp-sg13g2/$CELL.mag" > "$1/$CELL.mag"
    printf 'magic\ntech ihp-sg13g2\ntimestamp 1\n<< metal2 >>\nrect 0 0 60 60\n<< end >>\n' > "$1/part.mag"
}

# ----------------------------------------------------------------------------
# complete layouts pass
# ----------------------------------------------------------------------------

make_layout "$TMP/good"
grep -q '^use part' "$TMP/good/$CELL.mag" || fail "The layout has no subcell, adapt this test."
make_layout "$TMP/folder with blanks"
# the subcell beside a compressed layout, compressed or not, is found from another folder
make_layout "$TMP/gz"
gzip "$TMP/gz/$CELL.mag"
make_layout "$TMP/gz_all"
gzip "$TMP/gz_all/$CELL.mag" "$TMP/gz_all/part.mag"
for tool in drc lvs pex; do
    run $tool 0 "$TMP/good/$CELL.mag"
    run $tool 0 "$TMP/folder with blanks/$CELL.mag"
    run $tool 0 "$TMP/gz/$CELL.mag.gz"
done
run drc 0 "$TMP/gz_all/$CELL.mag.gz"

# ----------------------------------------------------------------------------
# incomplete Magic layouts
# ----------------------------------------------------------------------------

make_layout "$TMP/missing"
rm "$TMP/missing/part.mag"
run drc 7 "$TMP/missing/$CELL.mag" "part.mag couldn't be read"
run lvs 5 "$TMP/missing/$CELL.mag" "part.mag couldn't be read"
run pex 1 "$TMP/missing/$CELL.mag" "part.mag couldn't be read"

make_layout "$TMP/empty"
: > "$TMP/empty/part.mag"
run drc 7 "$TMP/empty/$CELL.mag" "File part contained format error"

make_layout "$TMP/cut"
sed -i '$d' "$TMP/cut/part.mag"
run drc 7 "$TMP/cut/$CELL.mag" "File part contained format error"

make_layout "$TMP/layer"
sed -i 's/metal2/nolayer/' "$TMP/layer/part.mag"
run drc 7 "$TMP/layer/$CELL.mag" 'Unrecognized layer (type) name "nolayer"'

make_layout "$TMP/circular"
sed -i "s/^<< end >>$/use $CELL top_0\ntransform 1 0 0 0 1 0\nbox 0 0 60 60\n<< end >>/" "$TMP/circular/part.mag"
run drc 7 "$TMP/circular/$CELL.mag" "Ignoring subcell $CELL of part"

# Magic changes to the technology of the layout, also if it is not the one of the PDK
make_layout "$TMP/technology"
sed -i 's/^tech ihp-sg13g2$/tech sky130A/' "$TMP/technology/part.mag"
run drc 7 "$TMP/technology/part.mag" "Loading technology sky130A"

# Magic refuses the path and goes on with an empty cell
for folder in "d[0]" "d,e"; do
    make_layout "$TMP/$folder"
    run drc 7 "$TMP/$folder/$CELL.mag" "Cell name contains illegal character"
done
run lvs 5 "$TMP/d,e/$CELL.mag" "Cell name contains illegal character"
run pex 1 "$TMP/d,e/$CELL.mag" "Cell name contains illegal character"

# only the checksum is wrong, so all lines can be read
make_layout "$TMP/gz_corrupt"
gzip "$TMP/gz_corrupt/$CELL.mag"
printf '\0\0\0\0\0\0\0\0' | dd of="$TMP/gz_corrupt/$CELL.mag.gz" bs=1 conv=notrunc \
    seek=$(($(stat -c %s "$TMP/gz_corrupt/$CELL.mag.gz") - 8)) 2> /dev/null
run drc 7 "$TMP/gz_corrupt/$CELL.mag.gz" "Could not decompress"
run lvs 5 "$TMP/gz_corrupt/$CELL.mag.gz" "Could not decompress"
run pex 1 "$TMP/gz_corrupt/$CELL.mag.gz" "Could not decompress"

# ----------------------------------------------------------------------------
# incomplete GDS layouts
# ----------------------------------------------------------------------------

# make_gds <cell> <GDS file to add, or none> <layer> <datatype> <subcell> <folder>: <cell> with a <subcell>, in full, with the subcell undefined, damaged and cut off
cat > "$TMP/make_gds.py" <<'EOF'
import os
import sys

import klayout.db as kdb

cell, gds, layer, datatype, sub, folder = sys.argv[1:]
ly = kdb.Layout()
if gds != "none":
    ly.read(gds)
top = ly.cell(cell) or ly.create_cell(cell)
part = ly.create_cell(sub)
part.shapes(ly.layer(int(layer), int(datatype))).insert(kdb.Box(0, 0, 600, 600))
top.insert(kdb.CellInstArray(part.cell_index(), kdb.Trans()))
for name in ("full", "undefined", "damaged", "cut"):
    os.makedirs(f"{folder}/{name}")
ly.write(f"{folder}/full/{cell}.gds")
with open(f"{folder}/full/{cell}.gds", "rb") as fh:
    data = fh.read()


def strname(name):
    """The record with the name of a cell definition."""
    raw = name.encode() + b"\0" * (len(name) % 2)
    return (len(raw) + 4).to_bytes(2, "big") + b"\x06\x06" + raw


# the definition gets another name, the reference stays
assert data.count(strname(sub)) == 1
with open(f"{folder}/undefined/{cell}.gds", "wb") as fh:
    fh.write(data.replace(strname(sub), strname("Z" * len(sub))))
# a BOX record instead of the XY record of the subcell
start = data.index(b"\x10\x03", data.index(strname(sub)))
with open(f"{folder}/damaged/{cell}.gds", "wb") as fh:
    fh.write(data[:start] + b"\x2d\x00" + data[start + 2:])
# without the ENDSTR of the last cell and the ENDLIB
with open(f"{folder}/cut/{cell}.gds", "wb") as fh:
    fh.write(data[:-8])
EOF
python3 "$TMP/make_gds.py" "$CELL" "$DATA/ihp-sg13g2/$CELL.gds" 10 0 part "$TMP/gds" >> "$LOG" 2>&1 || fail "make_gds.py failed."
run drc 0 "$TMP/gds/full/$CELL.gds"
run drc 7 "$TMP/gds/undefined/$CELL.gds" "Cell part couldn't be read"
run lvs 5 "$TMP/gds/undefined/$CELL.gds" "Cell part couldn't be read"
run pex 1 "$TMP/gds/undefined/$CELL.gds" "Cell part couldn't be read"
cd "$TMP/good" || fail "No folder <$TMP/good>."
run drc 0 "$TMP/gds/undefined/$CELL.gds" "Magic took part from <current working directory>"
cd - > /dev/null || fail "No way back from <$TMP/good>."
run drc 7 "$TMP/gds/damaged/$CELL.gds" "Unexpected record type"
run drc 7 "$TMP/gds/cut/$CELL.gds" "Unexpected EOF"

# a cell that the GDS does not define, but that Magic finds in the library of the PDK, is no error
# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1
python3 "$TMP/make_gds.py" libtop none 68 20 sky130_fd_sc_hd__tapvpwrvgnd_1 "$TMP/library" >> "$LOG" 2>&1 || fail "make_gds.py failed for sky130A."
run drc 0 "$TMP/library/undefined/libtop.gds" "Magic took sky130_fd_sc_hd__tapvpwrvgnd_1 from <$PDKPATH/libs.ref/"

if [ $FAILED -ne 0 ]; then
    echo "[ERROR] Test <sak-drc, sak-lvs and sak-pex of an incomplete layout> FAILED. Check the log file $LOG for details."
    exit 1
fi
echo "[INFO] Test <sak-drc, sak-lvs and sak-pex of an incomplete layout> passed."
exit 0
