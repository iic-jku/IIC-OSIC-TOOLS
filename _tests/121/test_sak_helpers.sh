#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the SAK helper scripts sak-layconv.sh, sak-gds-xor.py, sak-sch2svg.sh, sak-pin-reorder.py and sak-vlint.sh on small inputs, each with a good and a bad case.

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

# sak-sch2svg.sh needs a display for xschem. The labels of the schematic have to be in the SVG.
# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null
cp "$DIR/../055/inv.sch" . || fail "cannot copy the schematic"
expect sch2svg 0 timeout 60 xvfb-run -a sak-sch2svg.sh inv.sch
for label in in out VDD; do
    grep -q ">$label<" inv.svg 2> /dev/null || fail "the label $label is missing in the SVG of sak-sch2svg.sh"
done
expect sch2svg_missing 1 sak-sch2svg.sh none.sch

# sak-pin-reorder.py <symbol pins> <netlist> <expected .subckt line>: the netlist may hold device cells in front of the cell or behind it
reorder() {
    local pin
    for pin in $1; do echo "B 5 0 0 1 1 {name=$pin dir=inout}"; done > order.sym
    printf '%b' "$2" > order.spice
    expect reorder 0 sak-pin-reorder.py order.sym order.spice
    grep -qxF -- "$3" order.spice || fail "sak-pin-reorder.py does not write <$3>"
    [ "$(grep -v '^\.subckt' order.spice)" = "$(printf '%b' "$2" | grep -v '^\.subckt')" ] || fail "sak-pin-reorder.py changed more than the pin order in <$3>"
}
CAP='.subckt cap c1 c2\n.ends\n'
reorder "PLUS MINUS" '.subckt top MINUS PLUS\nR0 PLUS MINUS 1k\n.ends\n' ".subckt top PLUS MINUS"
reorder "PLUS MINUS" "$CAP.subckt top MINUS PLUS\nX0 PLUS MINUS cap\n.ends\n" ".subckt top PLUS MINUS"
# the same pins as the device cell: it is the cell that the other one calls, here with a parameter on a continuation line behind a comment
reorder "c2 c1" "$CAP.subckt top c1 c2\nX0 c1 c2\n* comment\n+ cap m = 2\n.ends\n" ".subckt top c2 c1"
grep -qx '.subckt cap c1 c2' order.spice || fail "sak-pin-reorder.py changed the device cell"
reorder "c2 c1" ".subckt top c1 c2\nX0 c1 c2 cap\n.ends\n$CAP" ".subckt top c2 c1"
# a cell that the top cell calls keeps its pins, as the call would be wrong with new ones
for call in "cap" "CAP w={2 * wn}" "cap params: w='wn + 1'" "cap w=(1u + 2*(1u + 1u)) \$ a comment" "cap ; a comment" "\$ a comment\n+ cap"; do
    printf '%b' ".subckt top a b\nX0 a b $call\n.ends\n$CAP" > called.spice && cp called.spice called.orig
    expect reorder_called 1 sak-pin-reorder.py order.sym called.spice
    grep -q "'cap' is called in this netlist" reorder_called.log || fail "sak-pin-reorder.py does not see the call <$call>"
    cmp -s called.spice called.orig || fail "sak-pin-reorder.py reorders a cell that is called as <$call>"
done
# no common pin is an error that leaves the netlist alone
printf '%b' "$CAP" > other.spice && cp other.spice other.orig
expect reorder_mismatch 1 sak-pin-reorder.py order.sym <(printf '.subckt top A B\n.ends\n') -o other.spice
cmp -s other.spice other.orig || fail "sak-pin-reorder.py writes a netlist although the pins do not match"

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
