#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the SAK helper scripts sak-layconv.sh, sak-gds-xor.py, sak-sch2svg.sh and sak-vlint.sh on small inputs, each with a good and a bad case.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
TEST_NAME="SAK helpers for layouts, schematics and Verilog"
WORKDIR=${RUNS_DIR}/${RAND}/121
mkdir -p "$WORKDIR" && cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1, see <$WORKDIR>."
    ERROR=1
}

ok() {
    [ "$DEBUG" = 1 ] && echo "[INFO] $1"
    return 0
}


DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# expect <name> <expected exit code> <command>...
expect() {
    local name=$1 want=$2 rc
    shift 2
    "$@" > "$name.log" 2>&1
    rc=$?
    if [ "$rc" -eq "$want" ]; then
        ok "$name"
    else
        fail "$name: exit code $rc, expected $want"
    fi
}

# b.gds has one more rectangle than a.gds
python3 - << 'EOF' || fail "cannot write the layouts"
import klayout.db as db
layout = db.Layout()
top = layout.create_cell("top")
top.shapes(layout.layer(8, 0)).insert(db.Box(0, 0, 1000, 1000))
top.shapes(layout.layer(10, 0)).insert(db.Box(0, 0, 2000, 500))
layout.write("a.gds")
top.shapes(layout.layer(8, 0)).insert(db.Box(3000, 0, 3500, 500))
layout.write("b.gds")
EOF

# sak-layconv.sh writes next to the input, and a round trip over OASIS keeps the layout
expect layconv_oas 0 sak-layconv.sh a.gds a.oas
expect layconv_gds 0 sak-layconv.sh a.oas a2.gds
expect layconv_zip 0 sak-layconv.sh -z a.gds z.oas
head -c 11 a.oas | grep -q '%SEMI-OASIS' || fail "sak-layconv.sh did not write OASIS"
gzip -t z.oas.gz 2> /dev/null || fail "sak-layconv.sh -z did not write a gzip file"
expect layconv_overwrite 4 sak-layconv.sh a.gds a.oas
expect layconv_missing 3 sak-layconv.sh none.gds c.oas

expect xor_equal 0 sak-gds-xor.py -o xor0.gds a.gds a2.gds
expect xor_deep 1 sak-gds-xor.py -H -o xor1.gds a.gds b.gds
expect xor_different 1 sak-gds-xor.py -o xor2.gds a.gds b.gds
grep -q 'Layer 8/0: 1 difference(s), 0.2500 um^2' xor_different.log || fail "sak-gds-xor.py does not report the added rectangle of 0.25 um^2"
expect xor_missing 2 sak-gds-xor.py a.gds none.gds

# different database units: the same result in both orders, also in deep mode with subcells, and no rounding to the coarser unit
python3 - << 'EOF' || fail "cannot write the layouts with different units"
import klayout.db as db
def write(name, unit, width):
    layout = db.Layout()
    layout.dbu = unit
    top, sub = layout.create_cell("top"), layout.create_cell("sub")
    sub.shapes(layout.layer(8, 0)).insert(db.DBox(0, 0, width, 1))
    for place in db.DTrans(0, False, 0, 0), db.DTrans(1, False, 6, 3), db.DTrans(2, True, 9, 9):
        top.insert(db.DCellInstArray(sub.cell_index(), place))
    layout.write(name)
write("u5.gds", 0.005, 1)
write("u2.gds", 0.002, 1)
write("u1.gds", 0.001, 1)
write("u1_wide.gds", 0.001, 1.002)
write("u_odd.gds", 0.001 * 2 ** 0.5, 1)
write("u_near.gds", 0.0010000004, 1)
write("u_float.gds", 0.00100000005, 1)
EOF
for mode in "" -H; do
    for pair in "u5 u1" "u1 u5" "u5 u2" "u2 u5"; do
        # shellcheck disable=SC2086
        expect "xor_units_equal$mode" 0 sak-gds-xor.py $mode -o xor3.gds ${pair% *}.gds ${pair#* }.gds
    done
    for pair in "u5 u1_wide" "u1_wide u5"; do
        # shellcheck disable=SC2086
        expect "xor_units_different$mode" 1 sak-gds-xor.py $mode -o xor4.gds ${pair% *}.gds ${pair#* }.gds
        grep -q 'Layer 8/0: 3 difference(s), 0.0060 um^2' "xor_units_different$mode.log" || fail "sak-gds-xor.py $mode $pair does not report 3 slivers of 0.002 um^2"
    done
done
# also two units that differ so little that a small layout is the same in both
for odd in u_odd u_near; do
    expect "xor_$odd" 2 sak-gds-xor.py u1.gds $odd.gds
    grep -q 'have no common grid' "xor_$odd.log" || fail "sak-gds-xor.py does not say that the units of u1.gds and $odd.gds have no common grid"
done

# a unit with the digits of a 32-bit float is the same one, but not without a message
expect xor_u_float 0 sak-gds-xor.py u1.gds u_float.gds
grep -q 'Database units differ (0.001 um vs. 0.00100000005 um)' xor_u_float.log || fail "sak-gds-xor.py does not say that the units of u1.gds and u_float.gds differ"

# sak-sch2svg.sh needs a display for xschem. The labels of the schematic have to be in the SVG.
# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null
cp "$DIR/../055/inv.sch" . || fail "cannot copy the schematic"
expect sch2svg 0 timeout 60 xvfb-run -a sak-sch2svg.sh inv.sch
for label in in out VDD; do
    grep -q ">$label<" inv.svg 2> /dev/null || fail "the label $label is missing in the SVG of sak-sch2svg.sh"
done
expect sch2svg_missing 1 sak-sch2svg.sh none.sch

# sak-vlint.sh exits with 0 also if a linter finds an error, so compare the messages
echo 'module m (input logic a, output logic y); assign y = ~a; endmodule' > m.sv
echo 'module m (input logic a, output logic y); assign y = ~a endmodule' > e.sv
for linter in i v l e u y; do
    sak-vlint.sh -$linter m.sv > "vlint_${linter}_good.log" 2>&1
    sak-vlint.sh -$linter e.sv > "vlint_${linter}_bad.log" 2>&1
    grep -q 'not available' "vlint_${linter}_good.log" && fail "sak-vlint.sh -$linter does not find its linter"
    grep -qiE 'syntax error|%Error|error:|ERROR:|\[ERR' "vlint_${linter}_good.log" && fail "sak-vlint.sh -$linter reports an error in a good module"
    if grep -qiE 'syntax error|%Error|error:|ERROR:|\[ERR|\[  ?SYNTAX\] : [1-9]' "vlint_${linter}_bad.log"; then
        ok "sak-vlint.sh -$linter"
    else
        fail "sak-vlint.sh -$linter does not report a syntax error"
    fi
done
expect vlint_missing 2 sak-vlint.sh none.sv

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <$TEST_NAME> FAILED."
    exit 1
else
    echo "[INFO] Test <$TEST_NAME> passed."
    exit 0
fi
