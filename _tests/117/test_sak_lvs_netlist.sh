#!/bin/bash
# SPDX-FileCopyrightText: 2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sak-lvs stops without a result if xschem left a part of the circuit
# out of the netlist. Without a symbol xschem writes a comment, without a
# schematic an empty subcircuit, and the rest matched a layout without that part.
#
# The layout is the inverter of test 023. The schematics add a block to it that
# the layout does not have, which both engines reported as a match.
#
# Set SAK_LVS=<path> to test a not-yet-installed version of the script.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP=${RUNS_DIR}/${RAND}/117
LOG=$TMP/sak_lvs_netlist.log
mkdir -p "$TMP"
: > "$LOG"

SAK=$(command -v "${SAK_LVS:-sak-lvs.py}")
# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1
unset XSCHEM_USER_LIBRARY_PATH
CELL=inv
LAYOUT=$DIR/../023/ihp-sg13g2/inv.gds
FAILED=0
COUNT=0

fail() {
    echo "[ERROR] $*"
    FAILED=1
}

# lvs <expected exit code> <schematic or netlist> [<text that the output has to contain>] [<option>...]
lvs() {
    local want=$1 schematic=$2 text=$3 rc out
    shift 3
    COUNT=$((COUNT+1))
    out=$TMP/out_$COUNT
    # xschem finds the symbols of the current folder
    (cd "$(dirname "$schematic")" && "$SAK" "$@" -w "$out" -s "$schematic" -l "$LAYOUT" -c "$CELL") > "$out.log" 2>&1 < /dev/null
    rc=$?
    { echo "==== $* $schematic: exit $rc, expected $want"; cat "$out.log"; } >> "$LOG"
    [ $rc -eq "$want" ] || fail "sak-lvs.py $* of <${schematic#"$TMP"/}> ended with exit $rc, expected $want."
    if [ -n "$text" ] && ! grep -qF -- "$text" "$out.log"; then
        fail "sak-lvs.py $* of <${schematic#"$TMP"/}> does not print <$text>."
    fi
}

# schematic <folder> [<line to add>...]: the inverter with more instances
schematic() {
    mkdir -p "$TMP/$1"
    { cat "$DIR/../023/ihp-sg13g2/inv.sch"; printf '%s\n' "${@:2}"; } > "$TMP/$1/inv.sch"
}

# block <folder> [<line to add>...]: the symbol and the schematic of a block with one pin
block() {
    cat > "$TMP/$1/blk.sym" <<'EOF'
v {xschem version=3.4.6 file_version=1.2}
G {}
K {type=subcircuit
format="@name @pinlist @symname"
template="name=x1"
}
V {}
S {}
E {}
L 4 -20 -20 20 -20 {}
B 5 -22.5 -2.5 -17.5 2.5 {name=A dir=inout}
EOF
    { printf 'v {xschem version=3.4.6 file_version=1.2}\nG {}\nK {}\nV {}\nS {}\nE {}\nC {iopin.sym} 0 0 0 0 {name=p1 lab=A}\n'; printf '%s\n' "${@:2}"; } > "$TMP/$1/blk.sch"
}

LONG=a_long_name_that_xschem_puts_on_the_next_line_0123456789_0123456789
GONE="C {nolib/gone.sym} 900 -300 0 0 {name=x9}"
BLOCK="C {blk.sym} 900 -300 0 0 {name=x9}
C {lab_pin.sym} 880 -300 0 0 {name=p9 lab=A}"

# ----------------------------------------------------------------------------
# symbol not found
# ----------------------------------------------------------------------------

schematic gone "$GONE"
lvs 5 "$TMP/gone/inv.sch" "The symbol <gone> of the instance <x9> in <inv> was not found." -m
lvs 5 "$TMP/gone/inv.sch" "The symbol <gone> of the instance <x9> in <inv> was not found." -k

schematic long "C {nolib/$LONG.sym} 900 -300 0 0 {name=x$LONG}"
lvs 5 "$TMP/long/inv.sch" "The symbol <$LONG> of the instance <x$LONG>" -k

# in a block below the top cell
schematic nested "$BLOCK"
block nested "$GONE"
lvs 5 "$TMP/nested/inv.sch" "The symbol <gone> of the instance <x9> in <blk> was not found." -m

# an instance that is not part of the circuit
schematic ignored "C {nolib/gone.sym} 900 -300 0 0 {name=x9 lvs_ignore=true}"
lvs 0 "$TMP/ignored/inv.sch" "" -m

# ----------------------------------------------------------------------------
# schematic not found
# ----------------------------------------------------------------------------

schematic empty "$BLOCK"
block empty
mv "$TMP/empty/blk.sch" "$TMP/empty/other.sch"
lvs 5 "$TMP/empty/inv.sch" "The schematic <$TMP/empty/blk.sch> of <blk> does not exist" -m
lvs 5 "$TMP/empty/inv.sch" "The schematic <$TMP/empty/blk.sch> of <blk> does not exist" -k
# a cell that is meant to be a black box gets to Netgen, which misses it in the layout
lvs 1 "$TMP/empty/inv.sch" "Netgen compares <blk> by their pins only (-B)." -m -H -B blk

# a schematic that holds only the pins, such as the one of a shield or a logo
schematic pins "$BLOCK"
block pins
lvs 0 "$TMP/pins/inv.sch" "" -m
lvs 0 "$TMP/pins/inv.sch" "" -k

# the symbol and the schematic in a folder of XSCHEM_USER_LIBRARY_PATH
schematic path "$BLOCK"
export XSCHEM_USER_LIBRARY_PATH=$TMP/pins
lvs 0 "$TMP/path/inv.sch" "" -m
unset XSCHEM_USER_LIBRARY_PATH
lvs 5 "$TMP/path/inv.sch" "The symbol <blk> of the instance <x9>" -m

# ----------------------------------------------------------------------------
# netlists that were written before
# ----------------------------------------------------------------------------

BODY=$(sed -n '/^X/p' "$TMP/out_1/inv_magic.spice")
[ -n "$BODY" ] || fail "No netlist of xschem, adapt this test."
NET=$TMP/netlists
mkdir -p "$NET"
# netlist <name> <sch_path of the top cell> <line in the top cell> [<line behind it>...]
netlist() {
    { printf '** sch_path: %s\n.subckt inv A Y VDD VSS\n%s\n%s\n.ends\n' "$2" "$BODY" "$3"; printf '%s\n' "${@:4}"; } > "$NET/$1.spice"
}
HERE=$TMP/gone/inv.sch
ELSEWHERE=/nowhere/inv.sch
EMPTY=("** sch_path: /nowhere/blk.sch" ".subckt blk A" "" ".ends")

netlist gone "$HERE" "*  x9 -  gone  IS MISSING !!!!"
lvs 5 "$NET/gone.spice" "The symbol <gone> of the instance <x9> in <inv> was not found." -m
netlist gone_elsewhere "$ELSEWHERE" "*  x9 -  gone  IS MISSING !!!!"
lvs 5 "$NET/gone_elsewhere.spice" "The symbol <gone> of the instance <x9> in <inv> was not found." -m
netlist empty "$HERE" "x9 A blk" "${EMPTY[@]}"
lvs 5 "$NET/empty.spice" "The schematic </nowhere/blk.sch> of <blk> does not exist" -m
# no schematic of the netlist is here, so a missing one means nothing
netlist empty_elsewhere "$ELSEWHERE" "x9 A blk" "${EMPTY[@]}"
lvs 0 "$NET/empty_elsewhere.spice" "[WARNING] The schematic </nowhere/blk.sch> of <blk> does not exist" -m
# the inverter does not use the incomplete cells
netlist unused "$HERE" "" "${EMPTY[@]}" ".subckt blk2 A" "*  x9 -  gone  IS MISSING !!!!" ".ends"
lvs 0 "$NET/unused.spice" "" -m
# the call of the empty cell in other forms: folded, with quoted values, as CDL
netlist folded "$HERE" $'x9\n* a comment\n+ A\n+ blk' "${EMPTY[@]}"
lvs 5 "$NET/folded.spice" "The schematic </nowhere/blk.sch> of <blk> does not exist" -m
netlist values "$HERE" "x9 A blk w='1u * 2' l = \"a + b\" m={2 + 1} n = 2 * 1 k=5 % 2 j=1,i=3" "${EMPTY[@]}"
lvs 5 "$NET/values.spice" "The schematic </nowhere/blk.sch> of <blk> does not exist" -m
netlist cdl "$HERE" "x9 A / blk \$PINS A=A" "${EMPTY[@]}"
lvs 5 "$NET/cdl.spice" "The schematic </nowhere/blk.sch> of <blk> does not exist" -m
# a folded comment with the line ends of Windows
netlist crlf "$HERE" $'*  x9 -\n*+  gone  IS MISSING !!!!'
sed -i 's/$/\r/' "$NET/crlf.spice"
lvs 5 "$NET/crlf.spice" "The symbol <gone> of the instance <x9> in <inv> was not found." -m
# a continuation behind a blank line, in a netlist that Netgen cannot compare with the inverter
netlist blank "$HERE" ""
sed -i 's/^\.subckt inv /&\n\n+ /' "$NET/blank.spice"
lvs 1 "$NET/blank.spice" "" -m
# Netgen takes the definition in front of the call
netlist included "$HERE" "x9 A blk" "${EMPTY[@]}"
printf '.subckt blk A\n.ends\n' > "$NET/blk.inc"
sed -i '1i .include blk.inc' "$NET/included.spice"
lvs 0 "$NET/included.spice" "" -m

if [ $FAILED -ne 0 ]; then
    echo "[ERROR] Test <sak-lvs with an incomplete netlist> FAILED. Check the log file $LOG for details."
    exit 1
fi
echo "[INFO] Test <sak-lvs with an incomplete netlist> passed."
exit 0
