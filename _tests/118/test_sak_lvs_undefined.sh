#!/bin/bash
# SPDX-FileCopyrightText: 2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sak-lvs -k fails if the netlist calls a subcircuit that it does not
# define. KLayout drops such a call without a message, so a netlist with a block
# or device that the layout does not have matched.
#
# The netlists are those of the inverters of test 023 with more calls.
#
# Set SAK_LVS=<path> to test a not-yet-installed version of the script.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA=$DIR/../023
TMP=${RUNS_DIR}/${RAND}/118
LOG=$TMP/sak_lvs_undefined.log
mkdir -p "$TMP"
: > "$LOG"

SAK=$(command -v "${SAK_LVS:-sak-lvs.py}")
FAILED=0
COUNT=0

fail() {
    echo "[ERROR] $*"
    FAILED=1
}

# netlist <CDL> <name> <line in the first subcircuit> [<line behind it>...]: a copy with more calls
netlist() {
    { awk -v new="$3" 'tolower($1) == ".ends" && !n { print new; n = 1 } { print }' "$1"; printf '%s\n' "${@:4}"; } > "$TMP/$2.cdl"
    grep -qF -- "${3%%$'\n'*}" "$TMP/$2.cdl" || fail "<$2.cdl> has no new call, adapt this test."
}

# lvs <expected exit code> <netlist> <layout> <top cell> <text that the output has to contain, or none> [<option>...]
lvs() {
    local want=$1 netlist=$2 layout=$3 cell=$4 text=$5 rc out
    shift 5
    COUNT=$((COUNT+1))
    out=$TMP/out_$COUNT
    "$SAK" -k "$@" -w "$out" -s "$netlist" -l "$layout" -c "$cell" > "$out.log" 2>&1 < /dev/null
    rc=$?
    { echo "==== -k $* $netlist: exit $rc, expected $want"; cat "$out.log"; } >> "$LOG"
    [ $rc -eq "$want" ] || fail "sak-lvs.py -k $* of <$(basename "$netlist")> ended with exit $rc, expected $want."
    if [ -n "$text" ] && ! grep -qF -- "$text" "$out.log"; then
        fail "sak-lvs.py -k $* of <$(basename "$netlist")> does not print <$text>."
    fi
    # without an undefined subcircuit there is no message about one
    if [ -z "$text" ] && grep -q "does not define" "$out.log"; then
        fail "sak-lvs.py -k $* of <$(basename "$netlist")> reports an undefined subcircuit."
    fi
}

# ----------------------------------------------------------------------------
# ihp-sg13g2
# ----------------------------------------------------------------------------

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1
CELL=sg13g2_inv_1
CDL=$DATA/ihp-sg13g2/$CELL.cdl
GDS=$DATA/ihp-sg13g2/$CELL.gds
UNDEFINED="are no devices of the KLayout deck, so they were not compared:"

lvs 0 "$CDL" "$GDS" $CELL ""

netlist "$CDL" block "Xbias A Y my_bias gain = 2 w='1u * 2'"
lvs 1 "$TMP/block.cdl" "$GDS" $CELL "$UNDEFINED my_bias"
# the same verdict in the --json object
"$SAK" -k --json -w "$TMP/json" -s "$TMP/block.cdl" -l "$GDS" -c $CELL 2>> "$LOG" > "$TMP/block.json"
python3 - "$TMP/block.json" >> "$LOG" 2>&1 << 'EOF' || fail "The --json object does not report the undefined subcircuit, see $TMP/block.json."
import json
import sys

with open(sys.argv[1], encoding="utf-8") as fh:
    result = json.load(fh)
print(result)
assert result["status"] != "clean" and "my_bias" in json.dumps(result)
EOF

netlist "$CDL" nested "Xsub A Y my_sub" ".subckt my_sub A Y" "Xbias A / My_Bias" ".ends"
lvs 1 "$TMP/nested.cdl" "$GDS" $CELL "$UNDEFINED My_Bias"

# defined in another file or behind the call, or called by a cell that the inverter does not use
printf '.subckt my_bias A Y\n.ends\n' > "$TMP/my_bias.inc"
printf '.subckt my_dac A Y\n.ends\n' > "$TMP/my_dac.inc"
# also on an indented continuation line and in front of values with blanks
netlist "$CDL" defined "Xbias A Y
  + MY_BIAS
Xdac A Y my_dac w = 2 * 1u m = 5 % 2 l = (1u + 2*(1u + 1u))
Xlogo my_logo" ".include '$TMP/my_bias.inc'" ".inc my_dac.inc" ".subckt my_logo" ".ends" ".subckt other A" "Xbias A nothing" ".ends"
lvs 0 "$TMP/defined.cdl" "$GDS" $CELL ""

# KLayout does not find the name of a block in front of a $ comment or behind a comment line, so it drops a transistor here
BLOCK=(".subckt my_off D G S" "MN1 D G S S sg13_lv_nmos m=1 w=740.00n l=130.00n ng=1" ".ends")
netlist "$CDL" off "Xoff Y VSS VSS my_off" "${BLOCK[@]}"
lvs 1 "$TMP/off.cdl" "$GDS" $CELL ""
netlist "$CDL" dollar "Xoff Y VSS VSS my_off \$ a comment" "${BLOCK[@]}"
lvs 1 "$TMP/dollar.cdl" "$GDS" $CELL "$UNDEFINED comment (the name that KLayout reads in <Xoff Y VSS VSS my_off \$ a comment>)"
netlist "$CDL" comment "Xoff Y VSS VSS
* a comment
+ my_off" "${BLOCK[@]}"
lvs 1 "$TMP/comment.cdl" "$GDS" $CELL "$UNDEFINED VSS"

# calls of the PDK for which the deck has no device
netlist "$CDL" pdk "Xtap VSS sub ptap1 a=1p
Xwell VDD well ntap1 a=1p
Xpad Y bondpad
Xpar Y VSS cparasitic C=1f"
lvs 0 "$TMP/pdk.cdl" "$GDS" $CELL ""

# KLayout reads only the section of a library that the .lib line names, and a $ within the name belongs to it
printf '%s\n' ".lib tt" ".subckt my_bias A Y" ".ends" ".endl tt" ".subckt my_outside A Y" ".ends" ".lib f\$f" ".subckt my_other A Y" ".ends" ".endl" > "$TMP/my.lib"
CALLS="Xbias A Y my_bias
Xother A Y my_other"
netlist "$CDL" sections "$CALLS" ".lib \"$TMP/my.lib\" 'TT'" ".lib my.lib f\$f;c"
lvs 0 "$TMP/sections.cdl" "$GDS" $CELL ""
netlist "$CDL" one_section "$CALLS
Xoutside A Y my_outside" ".lib '$TMP/my.lib' tt"
lvs 1 "$TMP/one_section.cdl" "$GDS" $CELL "$UNDEFINED my_other my_outside"

# a cell of this name in the layout does not show that it is complete
python3 - "$GDS" "$TMP/placeholder.gds" $CELL >> "$LOG" 2>&1 << 'EOF' || fail "No layout with a placeholder."
import sys

import klayout.db as kdb

ly = kdb.Layout()
ly.read(sys.argv[1])
cell = ly.create_cell("my_bias")
cell.shapes(ly.layer(134, 0)).insert(kdb.Box(0, 0, 100, 100))
ly.cell(sys.argv[3]).insert(kdb.CellInstArray(cell.cell_index(), kdb.Trans()))
ly.write(sys.argv[2])
EOF
lvs 1 "$TMP/block.cdl" "$TMP/placeholder.gds" $CELL "$UNDEFINED my_bias"
lvs 0 "$CDL" "$TMP/placeholder.gds" $CELL ""

# -W takes its verdict from the report
CHAIN=$DATA/ihp-sg13g2/invchain.cdl
WRAP=$DATA/ihp-sg13g2/invchain_wrap.gds
lvs 0 "$CHAIN" "$WRAP" invchain "" -W
netlist "$CHAIN" chain "Xbias VDD VSS my_bias"
lvs 1 "$TMP/chain.cdl" "$WRAP" invchain "$UNDEFINED my_bias" -W

# ----------------------------------------------------------------------------
# sky130A: devices are calls too, and the deck does not know all of them
# ----------------------------------------------------------------------------

# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1
CELL=sky130_fd_sc_hd__inv_1
CDL=$DATA/sky130A/${CELL}_xschem.cdl
GDS=$DATA/sky130A/$CELL.gds
lvs 0 "$CDL" "$GDS" $CELL ""
netlist "$CDL" device "XM9 Y A VGND VNB sky130_fd_pr__nfet_g5v0d16v0 L=0.7 W=5 nf=1 m=1"
lvs 1 "$TMP/device.cdl" "$GDS" $CELL "$UNDEFINED sky130_fd_pr__nfet_g5v0d16v0"

# a deck whose list of devices is not found checks nothing, instead of taking all devices for undefined
mkdir -p "$TMP/pdk/libs.tech/klayout"
cp -r "$PDKPATH/libs.tech/klayout/lvs" "$TMP/pdk/libs.tech/klayout/lvs"
chmod -R u+w "$TMP/pdk"
sed -i 's/\bDEVICE_LIST\b/DEVICES/g' "$TMP/pdk/libs.tech/klayout/lvs/sky130.lvs"
PDKPATH=$TMP/pdk lvs 0 "$CDL" "$GDS" $CELL "[WARNING] No list of devices in the deck"

# ----------------------------------------------------------------------------
# asap7 and TR-1um: an extra device of the deck is a mismatch, but no undefined
# subcircuit
# ----------------------------------------------------------------------------

# cell <GDS> <CDL> <cell> <name>: one cell of a library as <name>.gds and <name>_lib.cdl
cell() {
    awk -v cell="$3" 'tolower($1) == ".subckt" && $2 == cell { p = 1 } p { print } p && tolower($1) == ".ends" { exit }' "$2" > "$TMP/$4_lib.cdl"
    python3 - "$1" "$3" "$TMP/$4.gds" >> "$LOG" 2>&1 << 'EOF' || fail "No layout of <$3>."
import sys

import klayout.db as kdb

ly = kdb.Layout()
ly.read(sys.argv[1])
options = kdb.SaveLayoutOptions()
options.add_cell(ly.cell(sys.argv[2]).cell_index())
ly.write(sys.argv[3], options)
EOF
}

# shellcheck source=/dev/null
source sak-pdk-script.sh asap7 > /dev/null 2>&1
REF=$PDKPATH/libs.ref/asap7sc7p5t
CELL=INVx1_ASAP7_75t_R
cell "$REF/gds/asap7sc7p5t_28_R_220121a.gds" "$REF/cdl/asap7sc7p5t_28_R.cdl" $CELL asap7
lvs 0 "$TMP/asap7_lib.cdl" "$TMP/asap7.gds" $CELL ""
netlist "$TMP/asap7_lib.cdl" asap7_devices "XM9 Y A VSS VSS nmos_rvt l=20n nfin=3
XD9 VSS Y ndio w=1u l=1u
XR8 Y A VSS rtfr w=1u l=1u
XR9 Y A rm3 w=18n l=1u
XC9 Y A cmom_m4m7 w=1u l=1u"
lvs 1 "$TMP/asap7_devices.cdl" "$TMP/asap7.gds" $CELL ""

# shellcheck source=/dev/null
source sak-pdk-script.sh TR-1um > /dev/null 2>&1
REF=$PDKPATH/libs.ref/tr1um_os_sc_11t
CELL=tr1um_os_sc_11t__NAND2
cell "$REF/gds/tr1um_os_sc_11t.gds" "$REF/simulation/$CELL.spice" $CELL tr1um
lvs 0 "$TMP/tr1um_lib.cdl" "$TMP/tr1um.gds" $CELL ""
netlist "$TMP/tr1um_lib.cdl" tr1um_devices "XR9 A B F_RR w=2u l=10u m=1"
lvs 1 "$TMP/tr1um_devices.cdl" "$TMP/tr1um.gds" $CELL ""
netlist "$TMP/tr1um_lib.cdl" tr1um_block "X9 A B my_bias"
lvs 1 "$TMP/tr1um_block.cdl" "$TMP/tr1um.gds" $CELL "$UNDEFINED my_bias"

if [ $FAILED -ne 0 ]; then
    echo "[ERROR] Test <sak-lvs -k with undefined subcircuits> FAILED. Check the log file $LOG for details."
    exit 1
fi
echo "[INFO] Test <sak-lvs -k with undefined subcircuits> passed."
exit 0
