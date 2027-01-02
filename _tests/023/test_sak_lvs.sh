#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Smoke/regression test for sak-lvs.sh.
#
# Runs Magic+Netgen and KLayout LVS on a known-good standard cell inverter in
# all supported PDKs (sky130A, gf180mcuD, ihp-sg13g2, ihp-sg13cmos5l), covers
# the input variants (xschem schematic, SPICE/CDL/Verilog netlist, .gds/.mag/
# .klay.gds layout, gzipped layouts, positional auto-derive), checks in every
# PDK and with both engines that each class of error between netlist and layout
# is reported (wrong device parameters, wrong model, wrong connections, missing
# device, renamed port), and that invalid combinations are caught with the
# documented exit codes.
#
# The test data in this directory is derived from the standard cell libraries
# of the installed PDKs (see README.md for how to regenerate it).
#
# Set SAK_LVS=<path> to test a not-yet-installed version of the script.
#
# Only the verdict is printed on the console; the per-case results and the full
# command output go into the log. Set SAK_TEST_VERBOSE=1 to see every case.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/023
LOG=$WORKDIR/sak_lvs_test.log
mkdir -p "$WORKDIR"
: > "$LOG"

# allow testing a not-yet-installed script version, resolve to an absolute path
SAK_LVS=${SAK_LVS:-sak-lvs.sh}
SAK=$(command -v "$SAK_LVS")
if [ -z "$SAK" ]; then
    echo "[ERROR] Test <sak-lvs.sh regression> FAILED! <$SAK_LVS> not found. Check the log file $LOG for details."
    exit 1
fi

PASS=0
FAIL=0
KNOWN=0

# All tests of the suite run in parallel and share one console, so a test may
# only report its verdict there. Per-case results go into the log; set
# SAK_TEST_VERBOSE=1 to get them on the console while debugging a regression.
VERBOSE=${SAK_TEST_VERBOSE:-0}

# report the result of one case: always to the log, to the console only if the
# case failed or verbose mode is on
report() {
    local line=$1
    local failed=$2
    echo "$line" >> "$LOG"
    if [ "$failed" -ne 0 ] || [ "$VERBOSE" -ne 0 ]; then
        echo "$line"
    fi
}

# run one test case and compare the exit code against the expected one
check() {
    local name=$1
    local expect=$2
    shift 2
    {
        echo "===================================================================="
        echo "==== TEST: $name (expect exit $expect)"
        echo "==== CMD : $*"
    } >> "$LOG"
    "$@" >> "$LOG" 2>&1
    local rc=$?
    echo "==== EXIT: $rc" >> "$LOG"
    if [ "$rc" -eq "$expect" ]; then
        PASS=$((PASS+1))
        report "[PASS] $name" 0
    else
        FAIL=$((FAIL+1))
        report "[FAIL] $name (exit $rc, expected $expect)" 1
    fi
}

# copy a netlist or schematic with one deliberate error, an unchanged copy is a failed case
#   swap: drain and gate of the first device, short: its gate to its source, del: second device,
#   port: rename port <arg>, other kinds: apply the sed expression <arg>
mutate() {
    local kind=$1
    local in=$2
    local out=$3
    local arg=$4
    case $kind in
        swap)  awk '/^[XM]/ { n++; if (n == 1) { t = $2; $2 = $3; $3 = t } } { print }' "$in" > "$out" ;;
        short) awk '/^[XM]/ { n++; if (n == 1) { $3 = $4 } } { print }' "$in" > "$out" ;;
        del)   awk '/^[XM]/ { n++; if (n == 2) next } { print }' "$in" > "$out" ;;
        port)  sed "s/\b$arg\b/${arg}_renamed/g" "$in" > "$out" ;;
        *)     sed "$arg" "$in" > "$out" ;;
    esac
    if cmp -s "$in" "$out"; then
        FAIL=$((FAIL+1))
        report "[FAIL] mutation <$kind> did not change <$in>" 1
        return 1
    fi
}

# every error class has to end with exit 1, with -m (SPICE) and -k (CDL); w, l and m must
# show up as property errors under a matching topology. KLayout runs only <kinds for -k>
# (4 to 11 s per run). Set before: D, CELL, W, SPICE, CDL, PORT, SED_SPICE, SED_CDL
declare -A SED_SPICE SED_CDL
declare -A KIND_TEXT=(
    [w]="NMOS width doubled" [l]="NMOS length doubled" [m]="NMOS multiplier 2" [model]="NMOS of another model"
    [swap]="drain and gate swapped" [short]="gate tied to source" [del]="PMOS missing" [port]="port renamed"
)
lvs_error_classes() {
    local label=$1
    local kinds_k=${2:-w l m model swap short del port}
    local kind eng src ext arg net rep
    mkdir -p "$W/classes"
    for kind in w l m model swap short del port; do
        for eng in m k; do
            if [ "$eng" = k ] && ! echo " $kinds_k " | grep -q " $kind "; then
                continue
            fi
            if [ "$eng" = m ]; then
                src=$SPICE; ext=spice; arg=${SED_SPICE[$kind]}
            else
                src=$CDL; ext=cdl; arg=${SED_CDL[$kind]}
            fi
            [ "$kind" = port ] && arg=$PORT
            net=$W/classes/$kind.$ext
            mutate "$kind" "$src" "$net" "$arg" || continue
            check "$label: -$eng ${KIND_TEXT[$kind]}" 1 "$SAK" "-$eng" -s "$net" -l "$D/$CELL.gds" -c "$CELL" -w "$W/classes"
            if [ "$eng" = m ]; then
                rep=$W/classes/$CELL.magic.lvs/$CELL.lvs.out
                case $kind in
                    w|l|m) check "$label: ${KIND_TEXT[$kind]} is a property error" 0 bash -c "grep -q '^Final result: Circuits match uniquely\\.\$' '$rep' && grep -q '^Property errors were found\\.' '$rep'" ;;
                esac
            fi
        done
    done
}

# xschem schematic inv.sch with -b (both engines), then with the NMOS width doubled by <widen> (each engine)
lvs_schematic() {
    local label=$1
    local widen=$2
    local ws=$W/sch
    mkdir -p "$ws/wide"
    check "$label: -b xschem schematic + GDS"         0 "$SAK" -b -s "$D/inv.sch" -l "$D/inv.gds" -c inv -w "$ws"
    check "$label: -b wrote the reports of both engines" 0 bash -c "[ -f '$ws/inv.magic.lvs/inv.lvs.out' ] && find '$ws/inv.klayout.lvs' -name '*.lvsdb' | grep -q ."
    mutate w "$D/inv.sch" "$ws/wide/inv.sch" "$widen" || return
    check "$label: -m schematic with NMOS width doubled" 1 "$SAK" -m -s "$ws/wide/inv.sch" -l "$D/inv.gds" -c inv -w "$ws/wide"
    check "$label: -k schematic with NMOS width doubled" 1 "$SAK" -k -s "$ws/wide/inv.sch" -l "$D/inv.gds" -c inv -w "$ws/wide"
}

# -B with a cell without a device, a coil, which is plain wire for Magic: sak-lvs.sh extracts it as an abstract view. coil.gds holds one top cell per case
# next to the inverter <cell>, see make_layouts.py.
coil_netlist() { # <top cell> <ports> <instance cards> <black box> <its pins>
    { cat "$D/$CELL.spice"; printf '.subckt %s A Y VDD VSS %s\nXinv %s %s\n%b\n.ends\n.subckt %s %s\n.ends\n' \
        "$1" "$2" "$(sed -n 's/^\.subckt [^ ]* //p' "$D/$CELL.spice")" "$CELL" "$3" "$4" "$5"; } > "$W/coil/$1.spice"
}
coil_case() { # <tag> <expected exit code> <top cell> <black box> <text of the case>
    check "$1: -m -H -B $5" "$2" "$SAK" -m -H -B "$4" -s "$W/coil/$3.spice" -l "$D/coil.gds" -c "$3" -w "$W/coil"
}
coil_error() { # <tag> <top cell> <black box> <text of the case> <text of the finding>
    check "$1: -m -H -B fails $4" 0 bash -c "'$SAK' -m -H -B $3 -s '$W/coil/$2.spice' -l '$D/coil.gds' -c $2 -w '$W/coil' > '$W/coil/$2.log' 2>&1; [ \$? -eq 1 ] && grep -q '$5' '$W/coil/$2.log'"
}
coil_touch() { # <tag> <top cell> <black box> <text of the case>
    coil_error "$1" "$2" "$3" "$4" "touches a black box beside its pin shapes"
}
lvs_coil() { # <tag>
    mkdir -p "$W/coil"
    for c in ok swap none open touch wrong; do coil_netlist "coil_$c" "P N" "X1 P N coil" coil "LA LB"; done
    coil_case "$1" 0 coil_ok coil "a coil"
    check "$1: -B warns that the inside is not checked" 0 bash -c "'$SAK' -m -H -B coil -s '$W/coil/coil_ok.spice' -l '$D/coil.gds' -c coil_ok -w '$W/coil/warn' | grep -q 'inside of a black box is not checked'"
    check "$1: -m -H fails the coil without -B"   1 "$SAK" -m -H -s "$W/coil/coil_ok.spice" -l "$D/coil.gds" -c coil_ok -w "$W/coil/no_b"
    coil_case "$1" 1 coil_swap coil "fails a coil with swapped leads"
    coil_case "$1" 1 coil_none coil "fails a missing coil"
    coil_case "$1" 1 coil_open coil "fails an open lead"
    coil_case "$1" 1 coil_wrong coil "fails another cell in place of the coil"
    # Netgen finds no difference in these, since the contact is beside the pin shapes of the coil
    coil_touch "$1" coil_touch coil "a wire on the winding"
    coil_netlist coil_strap "P N" "X1 P N coil" coil "LA LB"
    coil_touch "$1" coil_strap coil "a wire from a lead to the winding"
    for c in ok corner far; do coil_netlist "coil_u_$c" "P N" "X1 P N coil_u" coil_u "LA LB"; done
    coil_case "$1" 0 coil_u_ok coil_u "a coil with one rectangle per side"
    coil_touch "$1" coil_u_corner coil_u "a wire along the first side to its corner"
    coil_touch "$1" coil_u_far coil_u "a wire along the first side to the next one"
    coil_netlist coil_twice "P N" "X1 P N coil_la2" coil_la2 "LA LB"
    coil_error "$1" coil_twice coil_la2 "a pin that is twice in the coil" "has the pin LA more than once"
    # the same layout with the black box named like its cell: the pin labels inside coil_lab are swapped
    coil_netlist coil_wrong "P N" "X1 P N coil_lab" coil_lab "LA LB"
    coil_case "$1" 1 coil_wrong coil_lab "fails swapped pin labels in the coil cell"
    coil_netlist coil_wrong "P N" "X1 N P coil_lab" coil_lab "LA LB"
    coil_case "$1" 0 coil_wrong coil_lab "the same with swapped nets in the netlist"
    coil_netlist coil_child "P N" "X1 P N coil_sub\n.ends\n.subckt coil_sub P N\nX1 P N coil" coil "LA LB"
    coil_case "$1" 0 coil_child coil "a coil in a child cell"
    coil_netlist coil_tapped "P N T" "X1 P N T coil_tap" coil_tap "LA LB LC"
    coil_case "$1" 0 coil_tapped coil_tap "a coil with a centre tap"
    coil_netlist coil_tapped "P N T" "X1 P T N coil_tap" coil_tap "LA LB LC"
    coil_case "$1" 1 coil_tapped coil_tap "fails a centre tap swapped with a lead"
    for c in two two_swap; do coil_netlist "coil_$c" "P N M" "X1 P N coil\nX2 P M coil" coil "LA LB"; done
    coil_case "$1" 0 coil_two coil "two coils"
    coil_case "$1" 1 coil_two_swap coil "fails swapped leads of the second coil"
    # two coils next to each other have to keep a space, since a contact between them is no contact beside the pin shapes of both
    for c in apart edge over deep array levels; do coil_netlist "coil_pair_$c" "P N Q R" "X1 P N coil_u\nX2 Q R coil_u" coil_u "LA LB"; done
    coil_netlist coil_pair_levels "P N Q R" "X1 P N coil_u\nX2 Q R coil_up2\n.ends\n.subckt coil_up2 P N\nX1 P N coil_up1\n.ends\n.subckt coil_up1 P N\nX1 P N coil_u" coil_u "LA LB"
    coil_case "$1" 0 coil_pair_apart coil_u "two coils with a space between them"
    for c in edge over deep array levels; do coil_error "$1" "coil_pair_$c" coil_u "two coils that touch ($c)" "black boxes touch or overlap"; done
    # the same from .mag files, where Magic reads a cell below the first level only when it needs it
    mkdir -p "$W/coil/mag"
    ( cd "$W/coil/mag" && printf 'crashbackups stop\ngds read %s\nload coil_child\nwriteall force\nquit -noprompt\n' "$D/coil.gds" > write.tcl &&
        magic -dnull -noconsole -rcfile "$PDKPATH/libs.tech/magic/$PDK.magicrc" write.tcl ) > "$W/coil/mag/write.log" 2>&1 < /dev/null
    check "$1: -m -H -B a coil in a child cell, .mag" 0 "$SAK" -m -H -B coil -s "$W/coil/coil_child.spice" -l "$W/coil/mag/coil_child.mag" -c coil_child -w "$W/coil/mag"
    check "$1: -m -H -B fails two coils that touch, .mag" 0 bash -c "'$SAK' -m -H -B coil_u -s '$W/coil/coil_pair_levels.spice' -l '$W/coil/mag/coil_pair_levels.mag' -c coil_pair_levels -w '$W/coil/mag' 2>&1 | grep -q 'black boxes touch or overlap'"
    # a coil inside of another black box and one beside it. The strap that joins the leads is on the pin shapes of the inner coil, which are no pins of the outer cell.
    for c in nest nest_short; do coil_netlist "coil_$c" "P N Q R" "X1 P N coil_out\nX2 Q R coil\n.ends\n.subckt coil_out OA OB\nX1 OA OB coil" coil "LA LB"; done
    for b in coil_out,coil coil,coil_out; do
        coil_case "$1" 0 coil_nest "$b" "a coil in another black box ($b)"
        coil_touch "$1" coil_nest_short "$b" "a strap over the leads of a coil in another black box ($b)"
    done
    sed 's/^X1 P N coil_out$/X1 N P coil_out/' "$W/coil/coil_nest.spice" > "$W/coil/coil_nest_swap.spice"
    check "$1: -m -H -B fails swapped leads of a coil in another black box" 1 "$SAK" -m -H -B coil_out,coil -s "$W/coil/coil_nest_swap.spice" -l "$D/coil.gds" -c coil_nest -w "$W/coil/nest"
    { sed '/^\.subckt coil /,$d' "$W/coil/coil_nest.spice"; printf '.subckt coil LA LB\nR1 LA LB 1\n.ends\n'; } > "$W/coil/coil_nest_r.spice"
    check "$1: -m -H -B fails a device in the coil of another black box in the netlist only" 1 "$SAK" -m -H -B coil_out,coil -s "$W/coil/coil_nest_r.spice" -l "$D/coil.gds" -c coil_nest -w "$W/coil/nest"
    # pins with a number as name, which Magic also takes for the index of a port
    coil_netlist coil_num "P N" "X1 P N coil_12" coil_12 "1 2"
    coil_case "$1" 0 coil_num coil_12 "a coil with numbers as pin names"
    coil_netlist coil_num "P N" "X1 N P coil_12" coil_12 "1 2"
    coil_case "$1" 1 coil_num coil_12 "fails swapped leads with numbers as pin names"
    coil_netlist coil_upper "P N Q R" "X1 P N coil\nX2 Q R coil" coil "LA LB"
    coil_error "$1" coil_upper coil "two cells with the same name in upper and lower case" "in upper and lower case only"
    # Magic writes the coil coil_via, which holds an array, as an empty subcircuit and a call of it into coil_in, which is no device. coil_in is mirrored.
    coil_netlist coil_wrap "P N Q R" "X1 N P coil_in\nX2 Q R coil\n.ends\n.subckt coil_in A B\nX1 A B coil_via\n.ends\n.subckt coil_via LA LB" coil "LA LB"
    coil_case "$1" 0 coil_wrap coil_in,coil_via,coil "a coil with an array in another black box"
    sed 's/coil_wrap /coil_wrap_touch /' "$W/coil/coil_wrap.spice" > "$W/coil/coil_wrap_touch.spice"
    coil_touch "$1" coil_wrap_touch coil_in,coil_via,coil "a wire on the black box around a coil with an array"
    sed -i 's/^X1 A B coil_via$/R1 A B 100/' "$W/coil/coil_wrap.spice"
    coil_error "$1" coil_wrap coil_in,coil_via,coil "a device in the black box around a coil with an array in the netlist only" "has no device in coil_in, .* R1 in coil_in"
    sed -i '/^R1 A B 100$/d; /^\.subckt coil_via/,/^\.ends/d' "$W/coil/coil_wrap.spice"
    coil_case "$1" 0 coil_wrap coil_in,coil "a black box around a coil that -B does not list"
    # the same with the inverter as the cell COIL_VIA, which is another one than coil_via for Magic
    cp "$W/coil/mag/$CELL.mag" "$W/coil/mag/COIL_VIA.mag"
    sed "s/^use $CELL /use COIL_VIA /" "$W/coil/mag/coil_wrap.mag" > "$W/coil/mag/wrap.tmp" && mv -f "$W/coil/mag/wrap.tmp" "$W/coil/mag/coil_wrap.mag"
    sed "s/$CELL/COIL_VIA/" "$W/coil/coil_wrap.spice" > "$W/coil/mag/coil_wrap.spice"
    check "$1: -m -H -B a cell with a device that is named like a coil in another black box, but in upper case" 0 "$SAK" -m -H -B coil_in,coil -s "$W/coil/mag/coil_wrap.spice" -l "$W/coil/mag/coil_wrap.mag" -c coil_wrap -w "$W/coil/mag"
    coil_netlist coil_array "P N" "X1 P N coil_field\n.ends\n.subckt coil_via LA LB" coil_field "C D"
    coil_case "$1" 0 coil_array coil_field,coil_via "an array of coils in another black box"
    coil_netlist coil_array "P N" "X1 P N coil_field\n.ends\n.subckt coil_via LA LB\n.ends\n.subckt coil_field C D\nR1 C D 100" none "A B"
    coil_error "$1" coil_array coil_field,coil_via "a device in the black box around an array of coils in the netlist only" "has no device in coil_field, .* R1 in coil_field"
    # the cards of a black box without a device in the layout: what calls a coil passes, whatever is or may be a device fails
    mkdir -p "$W/coil/inc/deep"
    printf 'R1 OA OB 100\n' > "$W/coil/inc/deep/r.inc"; printf '.include deep/r.inc\n' > "$W/coil/inc/r.inc"; printf '* a call\nX1 OA OB coil\n' > "$W/coil/inc/call.inc"
    printf '.subckt real A B\nR1 A B 100\n.ends\n.subckt real4 A B C D\nR1 A B 100\n.ends\n' > "$W/coil/inc/real.inc"
    # Netgen reads a comment behind a call as a part of it, so its last word can be the cell that is called, if that cell has as many pins
    for c in 'X1 OA OB coil m = 1' 'X1 OA OB coil params: m=1' 'X1 OA OB\n* comment\n+ coil\n+ M = 1' '.include inc/call.inc' '.subckt in A B\nX1 A B coil\n.ends\nX1 OA OB in' 'X1 OA OB coil\n.model d1 d' \
             'X1 OA OB coil $ real' 'X1 OA OB coil ; real'; do
        coil_netlist coil_nest "P N Q R" ".include inc/real.inc\nX1 P N coil_out\nX2 Q R coil\n.ends\n.subckt coil_out OA OB\n$c" coil "LA LB"
        coil_case "$1" 0 coil_nest coil_out,coil "a call of a coil in another black box: $c"
    done
    for c in 'r1 OA OB 100' '.include inc/r.inc' ".INCLUDE '$W/coil/inc/r.inc'" '.include inc/none.inc' '.lib inc/r.inc tt' 'X1 OA OB real' 'X1 OA OB\n* coil\n+ real' 'X1 OA OB real $ coil' 'X1 OA OB none' \
             'X1 OA OB coil $ real4' 'X1 OA OB coil ; real4' 'X1 OA OB\n+ coil ;or\n+ REAL4 m=2' \
             '.subckt in A B\n.ends\nR1 OA OB 100' '.subckt in A B\nR1 A B 100\n.ends\nX1 OA OB in' 'X1 OA OB stub'; do
        coil_netlist coil_nest "P N Q R" ".include inc/real.inc\nX1 P N coil_out\nX2 Q R coil\n.ends\n.subckt stub A B\n.ends\n.subckt coil_out OA OB\n$c" coil "LA LB"
        coil_error "$1" coil_nest coil_out,coil,stub "a device in the netlist only: $c" "the layout has no device in coil_out, but the netlist has 1: "
    done
    # a black box that the layout does not have needs no further Magic runs
    mkdir -p "$W/coil/bin"; printf '#!/bin/bash\necho run >> "%s"\nexec "%s" "$@"\n' "$W/coil/magic_runs" "$(command -v magic)" > "$W/coil/bin/magic"; chmod +x "$W/coil/bin/magic"
    { cat "$D/$CELL.spice"; printf '.subckt ghost A B\n.ends\n'; } > "$W/coil/ghost.spice"
    check "$1: -m -H -B with a black box of the netlist only runs Magic once" 0 bash -c ": > '$W/coil/magic_runs'; PATH='$W/coil/bin':\$PATH '$SAK' -m -H -B ghost -s '$W/coil/ghost.spice' -l '$D/$CELL.gds' -c '$CELL' -w '$W/coil/ghost' && [ \$(wc -l < '$W/coil/magic_runs') -eq 1 ]"
    # a device that is missing in the layout is not the inside of a black box
    { sed '/^\.subckt coil /,$d' "$W/coil/coil_ok.spice"; printf '.subckt coil LA LB\nR1 LA LB 1\n.ends\n'; } > "$W/coil/coil_r.spice"
    check "$1: -m -H -B fails a coil with a device in the netlist only" 1 "$SAK" -m -H -B coil -s "$W/coil/coil_r.spice" -l "$D/coil.gds" -c coil_ok -w "$W/coil/r"
}

# ============================================================================
# ihp-sg13g2: full matrix incl. the guard checks
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1

D=$DIR/ihp-sg13g2
CELL=sg13g2_inv_1
W=$WORKDIR/ihp
mkdir -p "$W" "$W/gz"

# gzipped layout variants are created at runtime
gzip -c "$D/$CELL.gds" > "$W/gz/$CELL.gds.gz"
gzip -c "$D/$CELL.mag" > "$W/gz/$CELL.mag.gz"
# files for the format guard checks
echo "dummy" > "$W/bad.xyz"

# valid runs
check "ihp: -m SPICE + GDS"                0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "ihp: -k CDL + GDS"                  0 "$SAK" -k -s "$D/$CELL.cdl"   -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "ihp: -m SPICE + MAG"                0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.mag" -c "$CELL" -w "$W"
check "ihp: -m SPICE + GDS.GZ"             0 "$SAK" -m -s "$D/$CELL.spice" -l "$W/gz/$CELL.gds.gz" -c "$CELL" -w "$W/gz"
check "ihp: -m SPICE + MAG.GZ"             0 "$SAK" -m -s "$D/$CELL.spice" -l "$W/gz/$CELL.mag.gz" -c "$CELL" -w "$W/gz"
check "ihp: -k CDL + GDS.GZ"               0 "$SAK" -k -s "$D/$CELL.cdl"   -l "$W/gz/$CELL.gds.gz" -c "$CELL" -w "$W/gz"
check "ihp: gz temp files cleaned up"      0 bash -c "! ls '$W/gz'/*.lvstmp.* 2>/dev/null"
check "ihp: -w creates multi-level dir"    0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W/deep/a/b"
check "ihp: -d debug run"                  0 "$SAK" -d -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"

# engine fallback and selection
check "ihp: -b SPICE falls back to Magic"  0 "$SAK" -b -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "ihp: -b CDL falls back to KLayout"  0 "$SAK" -b -s "$D/$CELL.cdl"   -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "ihp: -b MAG falls back to Magic"    0 "$SAK" -b -s "$D/$CELL.spice" -l "$D/$CELL.mag" -c "$CELL" -w "$W"
check "ihp: last engine flag wins (-m -k)" 0 "$SAK" -m -k -s "$D/$CELL.cdl" -l "$D/$CELL.gds" -c "$CELL" -w "$W"

# positional auto-derive (the cellname is resolved against the current dir only)
mkdir -p "$W/auto"
cp "$D/$CELL.spice" "$W/auto/$CELL.spice"
cp "$D/$CELL.gds"   "$W/auto/$CELL.gds"
check "ihp: auto-derive in current dir"    0 bash -c "cd '$W/auto'  && '$SAK' -m '$CELL'"

# KLayout-drawn layouts use the <cell>.klay.gds naming convention. The stored
# sg13g2_inv_1.klay.gds was saved by KLayout with library context, so it carries an
# extra $$$CONTEXT_INFO$$$ top cell that the GDS top cell guard must tolerate.
W5=$WORKDIR/ihp_klay
mkdir -p "$W5" "$W5/auto"
check "ihp: -m with .klay.gds layout"      0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.klay.gds" -c "$CELL" -w "$W5"
check "ihp: magic report in run dir"       0 bash -c "grep -qi 'Circuits match uniquely' '$W5/$CELL.magic.lvs/$CELL.lvs.out'"
check "ihp: -k with .klay.gds layout"      0 "$SAK" -k -s "$D/$CELL.cdl"   -l "$D/$CELL.klay.gds" -c "$CELL" -w "$W5"
cp "$D/$CELL.spice"    "$W5/auto/$CELL.spice"
cp "$D/$CELL.klay.gds" "$W5/auto/$CELL.klay.gds"
check "ihp: auto-derive finds .klay.gds"   0 bash -c "cd '$W5/auto' && '$SAK' -m '$CELL'"

# reuse a netlist that already is the target file in the workdir (the script must not delete its own input)
cp "$D/$CELL.spice" "$W/${CELL}_magic.spice"
check "ihp: -s reuses netlist in workdir"  0 "$SAK" -m -s "$W/${CELL}_magic.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"

# LVS mismatch detection (broken netlists must FAIL with exit 1)
check "ihp: -m broken SPICE reports mismatch" 1 "$SAK" -m -s "$D/${CELL}_broken.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "ihp: -k broken CDL reports mismatch"   1 "$SAK" -k -s "$D/${CELL}_broken.cdl"   -l "$D/$CELL.gds" -c "$CELL" -w "$W"

# every class of error, with both engines
SPICE=$D/$CELL.spice
CDL=$D/$CELL.cdl
PORT=Y
SED_SPICE=([w]='s/w=740.00n/w=1.48u/' [l]='0,/l=130.00n/s//l=260.00n/' [m]='0,/ m=1/s// m=2/' [model]='0,/sg13_lv_nmos/s//sg13_hv_nmos/')
SED_CDL=([w]='s/w=740.00n/w=1.48u/' [l]='0,/l=130.00n/s//l=260.00n/' [m]='0,/ m=1/s// m=2/' [model]='0,/sg13_lv_nmos/s//sg13_hv_nmos/')
lvs_error_classes "ihp"

# mm_ok=1 as written by the IHP xschem symbols must not cause a property error
mutate mm_ok "$SPICE" "$W/classes/mm_ok.spice" '/^X/s/$/ mm_ok=1/' &&
    check "ihp: -m SPICE with mm_ok=1"     0 "$SAK" -m -s "$W/classes/mm_ok.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W/classes"

# xschem schematic, both engines
lvs_schematic "ihp" 's/^w=0.74u$/w=1.48u/'

# Verilog netlist against a hierarchical layout of two inverters, then with the second one rewired
W6=$WORKDIR/ihp_hier
mkdir -p "$W6/rewired"
check "ihp: -m Verilog + hierarchical GDS"  0 "$SAK" -m -s "$D/invchain.v" -l "$D/invchain.gds" -c invchain -w "$W6"
mutate rewire "$D/invchain.v" "$W6/rewired/invchain.v" 's/\.A(n1)/.A(A)/' &&
    check "ihp: -m Verilog with an instance rewired" 1 "$SAK" -m -s "$W6/rewired/invchain.v" -l "$D/invchain.gds" -c invchain -w "$W6/rewired"
# the same hierarchical layout against netlists on transistor level
check "ihp: -m SPICE + hierarchical GDS"    0 "$SAK" -m -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6"
check "ihp: -k CDL + hierarchical GDS"      0 "$SAK" -k -s "$D/invchain.cdl"   -l "$D/invchain.gds" -c invchain -w "$W6"

# -H: Magic keeps the hierarchy, Netgen compares cell by cell
check "ihp: -m -H SPICE + hierarchical GDS" 0 "$SAK" -m -H -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/hier"
check "ihp: -m -H keeps the inverter cell"  0 grep -q -i '^\.subckt sg13g2_inv_1' "$W6/hier/invchain.magic.lvs/invchain.ext.spc"
check "ihp: -m flattens it without -H"      1 grep -q -i '^\.subckt sg13g2_inv_1' "$W6/invchain.magic.lvs/invchain.ext.spc"
mutate swap "$D/invchain.spice" "$W6/hier_swap.spice" &&
    check "ihp: -m -H with drain and gate swapped" 1 "$SAK" -m -H -s "$W6/hier_swap.spice" -l "$D/invchain.gds" -c invchain -w "$W6/hier_swap"
# -F: the pSD implant of the inverters sits in the top cell. Magic sets the device types per cell while it reads the GDS,
# so the inverter extracts wrong hierarchically and also in the flat mode, unless -F reads it flat. KLayout needs nothing.
mutate rename "$D/invchain.spice" "$W6/invchain_psd.spice" 's/^\.subckt invchain /.subckt invchain_psd /' &&
mutate rename "$D/invchain.cdl" "$W6/invchain_psd.cdl" 's/^\.SUBCKT invchain /.SUBCKT invchain_psd /' && {
    check "ihp: -m -H implant in the parent fails"  1 "$SAK" -m -H -s "$W6/invchain_psd.spice" -l "$D/invchain_psd.gds" -c invchain_psd -w "$W6/psd_h"
    check "ihp: -m implant in the parent fails"     1 "$SAK" -m    -s "$W6/invchain_psd.spice" -l "$D/invchain_psd.gds" -c invchain_psd -w "$W6/psd_f"
    check "ihp: -m -H -F implant in the parent"     0 "$SAK" -m -H -F inv_psd -s "$W6/invchain_psd.spice" -l "$D/invchain_psd.gds" -c invchain_psd -w "$W6/psd_hf"
    check "ihp: -m -F implant in the parent"        0 "$SAK" -m -F inv_psd    -s "$W6/invchain_psd.spice" -l "$D/invchain_psd.gds" -c invchain_psd -w "$W6/psd_ff"
    check "ihp: -k implant in the parent"           0 "$SAK" -k -s "$W6/invchain_psd.cdl" -l "$D/invchain_psd.gds" -c invchain_psd -w "$W6/psd_k"
}
# -J: the VSS strap carries a second label VSS2, the netlist has one port VSS
mutate rename "$D/invchain.cdl" "$W6/invchain_joined.cdl" 's/^\.SUBCKT invchain /.SUBCKT invchain_joined /' && {
    check "ihp: -k joined labels fail without -J"   1 "$SAK" -k -s "$W6/invchain_joined.cdl" -l "$D/invchain_joined.gds" -c invchain_joined -w "$W6/join"
    check "ihp: -k -J VSS,VSS2"                     0 "$SAK" -k -J VSS,VSS2 -s "$W6/invchain_joined.cdl" -l "$D/invchain_joined.gds" -c invchain_joined -w "$W6/join_ok"
    check "ihp: -k -J names the netlist net first"  1 "$SAK" -k -J VSS2,VSS -s "$W6/invchain_joined.cdl" -l "$D/invchain_joined.gds" -c invchain_joined -w "$W6/join_order"
    check "ihp: -k a repeated -J reads every group" 0 "$SAK" -k -J A,B -J VSS,VSS2 -s "$W6/invchain_joined.cdl" -l "$D/invchain_joined.gds" -c invchain_joined -w "$W6/join_two"
}
# -W: invchain one level down in a top cell without labels, the netlist is the chain under the wrapper's name
mutate rename "$D/invchain.cdl" "$W6/invchain_wrap.cdl" 's/^\.SUBCKT invchain A Y VDD VSS$/.SUBCKT invchain_wrap/; /PININFO/d' &&
mutate swapnames "$W6/invchain_wrap.cdl" "$W6/invchain_wrap_swap.cdl" 's/ A / Y_tmp /g; s/ Y / A /g; s/ Y_tmp / Y /g' && {
    check "ihp: -k wrapper fails without -W"        1 "$SAK" -k -s "$W6/invchain_wrap.cdl" -l "$D/invchain_wrap.gds" -c invchain_wrap -w "$W6/wrap"
    check "ihp: -k -W wrapper"                      0 "$SAK" -k -W -s "$W6/invchain_wrap.cdl" -l "$D/invchain_wrap.gds" -c invchain_wrap -w "$W6/wrap_ok"
    check "ihp: -k -W with two pad names swapped"   1 "$SAK" -k -W -s "$W6/invchain_wrap_swap.cdl" -l "$D/invchain_wrap.gds" -c invchain_wrap -w "$W6/wrap_swap"
}
# -W with -J: inside the wrapper the input of the chain carries a second label A2, a named net with two labels
mutate rename "$D/invchain.cdl" "$W6/invchain_wrap_joined.cdl" 's/^\.SUBCKT invchain A Y VDD VSS$/.SUBCKT invchain_wrap_joined/; /PININFO/d' && {
    check "ihp: -k -W joined labels fail without -J" 1 "$SAK" -k -W -s "$W6/invchain_wrap_joined.cdl" -l "$D/invchain_wrap_joined.gds" -c invchain_wrap_joined -w "$W6/wrap_join"
    check "ihp: -k -W -J A,A2"                      0 "$SAK" -k -W -J A,A2 -s "$W6/invchain_wrap_joined.cdl" -l "$D/invchain_wrap_joined.gds" -c invchain_wrap_joined -w "$W6/wrap_join_ok"
}
# -H writes a top cell without ports as a subcircuit, so Netgen finds the wrapper by its name
{ cat "$D/invchain.spice"; printf '.subckt invchain_wrap\nXchain A Y VDD VSS invchain\n.ends\n'; } > "$W6/invchain_wrap.spice"
check "ihp: -m -H wrapper without ports"            0 "$SAK" -m -H -s "$W6/invchain_wrap.spice" -l "$D/invchain_wrap.gds" -c invchain_wrap -w "$W6/wrap_m"
# the blind spot of -H on a wrapper: Netgen matches the pins of the chain cell by their connections, so pin names swapped inside
# the chain pass under the wrapper, and the chain cell on its own fails
mutate swapnames "$D/invchain.spice" "$W6/invchain_pinswap.spice" 's/ A / Y_tmp /g; s/ Y / A /g; s/ Y_tmp / Y /g' && {
    { cat "$W6/invchain_pinswap.spice"; printf '.subckt invchain_wrap\nXchain A Y VDD VSS invchain\n.ends\n'; } > "$W6/invchain_wrap_pinswap.spice"
    check "ihp: -m -H wrapper passes swapped pin names" 0 "$SAK" -m -H -s "$W6/invchain_wrap_pinswap.spice" -l "$D/invchain_wrap.gds" -c invchain_wrap -w "$W6/wrap_m_pinswap"
    check "ihp: -m -H chain cell with swapped pin names" 1 "$SAK" -m -H -s "$W6/invchain_pinswap.spice" -l "$D/invchain.gds" -c invchain -w "$W6/hier_pinswap"
}
# the blind spot of -W: a pad without its label is an unnamed net inside the wrapper and passes, the design cell on its own fails
mutate rename "$D/invchain.cdl" "$W6/invchain_wrap_nolabel.cdl" 's/^\.SUBCKT invchain A Y VDD VSS$/.SUBCKT invchain_wrap_nolabel/; /PININFO/d' &&
mutate rename "$D/invchain.cdl" "$W6/invchain_nolabel.cdl" 's/^\.SUBCKT invchain /.SUBCKT invchain_nolabel /' && {
    check "ihp: -k -W passes a missing pad label with a warning" 0 bash -c "'$SAK' -k -W -s '$W6/invchain_wrap_nolabel.cdl' -l '$D/invchain_wrap_nolabel.gds' -c invchain_wrap_nolabel -w '$W6/nolabel_w' > '$W6/nolabel_w.log' 2>&1 && grep -q 'missing pad label passes' '$W6/nolabel_w.log'"
    check "ihp: -k design cell without its label"   1 "$SAK" -k -s "$W6/invchain_nolabel.cdl" -l "$D/invchain_wrap_nolabel.gds" -c invchain_nolabel -w "$W6/nolabel_c"
}
# -B: the inverter as a black box. The netlist calls sg13g2_inv_1 twice, so with -B Netgen compares the two instances by their
# pins and not by their devices: a wrong W inside the inverter passes with -B and fails without, swapped pins fail with it.
{ cat "$D/$CELL.spice"; printf '.subckt invchain A Y VDD VSS\nXi0 n1 A VDD VSS sg13g2_inv_1\nXi1 Y n1 VDD VSS sg13g2_inv_1\n.ends\n'; } > "$W6/invchain_bb.spice"
check "ihp: -m -H hierarchical netlist"             0 "$SAK" -m -H -s "$W6/invchain_bb.spice" -l "$D/invchain.gds" -c invchain -w "$W6/bb_ref"
check "ihp: -m -H -B sg13g2_inv_1"                  0 "$SAK" -m -H -B sg13g2_inv_1 -s "$W6/invchain_bb.spice" -l "$D/invchain.gds" -c invchain -w "$W6/bb"
check "ihp: -B leaves the given netlist as it is"   0 grep -q '^XN0 ' "$W6/invchain_bb.spice"
# the inverter subcircuit is there and empty: exit 0 only if it is found and has no line before its .ends
EMPTY_INV='/^\.subckt sg13g2_inv_1 /{f=1;s++;next} f&&/^\.ends/{f=0} f{n++} END{exit !(s>0 && n==0)}'
check "ihp: -B empties the inverter in the layout netlist" 0 awk "$EMPTY_INV" "$W6/bb/invchain.magic.lvs/invchain.ext.spc"
check "ihp: -B empties it in the copy of the netlist" 0 awk "$EMPTY_INV" "$W6/bb/invchain.magic.lvs/invchain_netgen.spice"
check "ihp: -m -H keeps it without -B"              1 awk "$EMPTY_INV" "$W6/bb_ref/invchain.magic.lvs/invchain.ext.spc"
# --json: the black box report starts with the pins of a cell, which sak-report.py has to read as Netgen's. The directory of the tested
# script goes first in the PATH, so that its sak-report.py is the one called, as for an installed script.
check "ihp: --json -m -H -B reads as clean"         0 bash -c "PATH='$(dirname "$SAK")':\"\$PATH\" '$SAK' --json -m -H -B sg13g2_inv_1 -s '$W6/invchain_bb.spice' -l '$D/invchain.gds' -c invchain -w '$W6/bb_json' 2> /dev/null | python3 -c 'import json, sys; sys.exit(json.load(sys.stdin)[\"status\"] != \"clean\")'"
# a stub (an empty subcircuit in one netlist only) is compared by its pins by Netgen itself, so it fails unless -B lists it
{ printf '.subckt sg13g2_inv_1 Y A VDD VSS\n.ends\n'; sed -n '/^\.subckt invchain /,/^\.ends/p' "$W6/invchain_bb.spice"; } > "$W6/invchain_stub.spice"
check "ihp: -m -H fails a stub of the inverter"     1 "$SAK" -m -H -s "$W6/invchain_stub.spice" -l "$D/invchain.gds" -c invchain -w "$W6/stub"
check "ihp: -m -H -B passes the stub"               0 "$SAK" -m -H -B sg13g2_inv_1 -s "$W6/invchain_stub.spice" -l "$D/invchain.gds" -c invchain -w "$W6/stub_b"
# sak-report.py reads the stub report as clean, so --json carries the finding of sak-lvs.sh as a note
check "ihp: --json -m -H gives a stub as findings with a note" 0 bash -c "PATH='$(dirname "$SAK")':\"\$PATH\" '$SAK' --json -m -H -s '$W6/invchain_stub.spice' -l '$D/invchain.gds' -c invchain -w '$W6/stub_json' 2> /dev/null | python3 -c 'import json, sys; o = json.load(sys.stdin); sys.exit(not (o[\"status\"] == \"findings\" and any(\"empty in one netlist only\" in n for n in o.get(\"notes\", []))))'"
# -B names compare without case, as Netgen reads the netlist
sed 's/sg13g2_inv_1/SG13G2_INV_1/g; s/^\.subckt /.SUBCKT /; s/^\.ends/.ENDS/; s/^\(XN0 Y A VSS VSS sg13_lv_nmos\) w=740.00n/\1 w=1.48u/' "$W6/invchain_bb.spice" > "$W6/invchain_bb_upper.spice"
check "ihp: -m -H -B matches an upper case black box" 0 bash -c "'$SAK' -m -H -B sg13g2_inv_1 -s '$W6/invchain_bb_upper.spice' -l '$D/invchain.gds' -c invchain -w '$W6/bb_upper' > '$W6/bb_upper.log' 2>&1 && ! grep -q 'no subcircuit' '$W6/bb_upper.log'"
# a -B cell in one netlist only is emptied there with a warning
{ cat "$W6/invchain_bb.spice"; printf '.subckt spare P\n.ends\n'; } > "$W6/invchain_spare.spice"
check "ihp: -m -H -B warns about a cell of one netlist" 0 bash -c "'$SAK' -m -H -B sg13g2_inv_1,spare -s '$W6/invchain_spare.spice' -l '$D/invchain.gds' -c invchain -w '$W6/bb_spare' > '$W6/bb_spare.log' 2>&1 && grep -q 'spare> is no subcircuit of the layout netlist' '$W6/bb_spare.log'"
# the copy of the netlist keeps a relative .include working, and a comment between a card and its continuation keeps the card whole
mkdir -p "$W6/inc"
cp "$D/$CELL.spice" "$W6/inc/invlib.spice"
{ printf '.include invlib.spice\n'; sed -n '/^\.subckt invchain /,/^\.ends/p' "$W6/invchain_bb.spice"; } > "$W6/inc/top.spice"
check "ihp: -m -H -D keeps a relative .include"     0 "$SAK" -m -H -D dantenna -s "$W6/inc/top.spice" -l "$D/invchain.gds" -c invchain -w "$W6/inc_d"
check "ihp: -D writes the .include path absolute"   0 grep -q -F ".include $W6/inc/invlib.spice" "$W6/inc_d/invchain.magic.lvs/invchain_netgen.spice"
{ printf '.include %s\n' "$W6/inc/invlib.spice"; sed -n '/^\.subckt invchain /,/^\.ends/p' "$W6/invchain_bb.spice"; } > "$W6/inc/top_abs.spice"
check "ihp: -m -H -D keeps an absolute .include"    0 "$SAK" -m -H -D dantenna -s "$W6/inc/top_abs.spice" -l "$D/invchain.gds" -c invchain -w "$W6/inc_abs"
# -B does not edit an included file, so a black box defined there is emptied in the layout netlist only, with a warning, and fails as a stub
check "ihp: -m -H -B on a cell of an included file warns and fails" 0 bash -c "'$SAK' -m -H -B sg13g2_inv_1 -s '$W6/inc/top.spice' -l '$D/invchain.gds' -c invchain -w '$W6/inc_b' > '$W6/inc_b.log' 2>&1; [ \$? -eq 1 ] && grep -q 'does not edit included files' '$W6/inc_b.log'"
sed 's/^\(XN0 Y A VSS VSS\) \(sg13_lv_nmos.*\)$/\1\n* a comment\n+ \2/' "$D/$CELL.spice" > "$W6/inv_comment.spice"
check "ihp: -m -D keeps a card with a comment in its continuation" 0 "$SAK" -m -D dantenna -s "$W6/inv_comment.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/comment_d"
# Netgen does not join a continuation after a blank line or an indented comment, nor an indented "+", and the copy of -D reads them alike
sed 's/^\(XN0 Y A VSS VSS\) \(sg13_lv_nmos.*\)$/\1\n\n+ \2/' "$D/$CELL.spice" > "$W6/inv_cont_blank.spice"
sed 's/^\(XN0 Y A VSS VSS\) \(sg13_lv_nmos.*\)$/\1\n  * a note\n+ \2/' "$D/$CELL.spice" > "$W6/inv_cont_icomment.spice"
sed 's/^\(XN0 Y A VSS VSS\) \(sg13_lv_nmos.*\)$/\1\n  + \2/' "$D/$CELL.spice" > "$W6/inv_cont_iplus.spice"
for v in blank icomment iplus; do
    check "ihp: -m fails a continuation after $v"       1 "$SAK" -m -s "$W6/inv_cont_$v.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/cont_$v"
    check "ihp: -m -D fails it as well ($v)"            1 "$SAK" -m -D dantenna -s "$W6/inv_cont_$v.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/cont_${v}_d"
done
mutate bbw "$W6/invchain_bb.spice" "$W6/invchain_bb_w.spice" 's/^XN0 Y A VSS VSS sg13_lv_nmos w=740.00n/XN0 Y A VSS VSS sg13_lv_nmos w=1.48u/' && {
    check "ihp: -m -H -B passes a wrong W inside the black box" 0 "$SAK" -m -H -B sg13g2_inv_1 -s "$W6/invchain_bb_w.spice" -l "$D/invchain.gds" -c invchain -w "$W6/bb_w"
    check "ihp: -m -H fails the same W without -B"  1 "$SAK" -m -H -s "$W6/invchain_bb_w.spice" -l "$D/invchain.gds" -c invchain -w "$W6/bb_w_no"
}
mutate bbpins "$W6/invchain_bb.spice" "$W6/invchain_bb_pins.spice" 's/^Xi1 Y n1 /Xi1 n1 Y /' &&
    check "ihp: -m -H -B fails swapped pins of a black box" 1 "$SAK" -m -H -B sg13g2_inv_1 -s "$W6/invchain_bb_pins.spice" -l "$D/invchain.gds" -c invchain -w "$W6/bb_pins"
# a black box is compared by its pin names, so a pin renamed in one netlist fails
mutate bbren "$W6/invchain_bb.spice" "$W6/invchain_bb_ren.spice" 's/^\(\.subckt sg13g2_inv_1 .*\) A /\1 IN /' &&
    check "ihp: -m -H -B fails a renamed pin of a black box" 1 "$SAK" -m -H -B sg13g2_inv_1 -s "$W6/invchain_bb_ren.spice" -l "$D/invchain.gds" -c invchain -w "$W6/bb_ren"
lvs_coil "ihp"
# -D: Magic writes w and l of a diode in the order of its orientation. In the antenna cell turned by 90 degrees it writes them for
# dpantenna the other way round than the library netlist, and -D gives both netlists the longer side as w.
mutate rename "$D/sg13g2_antennanp.spice" "$W6/antennanp_r90.spice" 's/^\.subckt sg13g2_antennanp /.subckt antennanp_r90 /' && {
    check "ihp: -m turned antenna diodes fail without -D" 1 "$SAK" -m -s "$W6/antennanp_r90.spice" -l "$D/antennanp_r90.gds" -c antennanp_r90 -w "$W6/ant"
    check "ihp: -m -D dantenna,dpantenna"           0 "$SAK" -m -D dantenna,dpantenna -s "$W6/antennanp_r90.spice" -l "$D/antennanp_r90.gds" -c antennanp_r90 -w "$W6/ant_d"
    check "ihp: -m -D names the model it swaps"     1 "$SAK" -m -D dantenna -s "$W6/antennanp_r90.spice" -l "$D/antennanp_r90.gds" -c antennanp_r90 -w "$W6/ant_one"
    check "ihp: -m -D on the cell as drawn"         0 "$SAK" -m -D dantenna,dpantenna -s "$D/sg13g2_antennanp.spice" -l "$D/sg13g2_antennanp.gds" -c sg13g2_antennanp -w "$W6/ant_c"
    check "ihp: -m -D warns about a model of neither netlist" 0 bash -c "'$SAK' -m -D dantenna,dpantenna,nosuchdiode -s '$W6/antennanp_r90.spice' -l '$D/antennanp_r90.gds' -c antennanp_r90 -w '$W6/ant_x' > '$W6/ant_x.log' 2>&1 && grep -q 'no diode of the model <nosuchdiode>' '$W6/ant_x.log'"
}
# -D on D cards, the form of a CDL netlist, which Netgen matches with the X cards Magic writes
mutate dcard "$W6/antennanp_r90.spice" "$W6/antennanp_r90_d.spice" 's/^XD\([01]\) /D\1 /' && {
    check "ihp: -m turned diodes as D cards fail without -D" 1 "$SAK" -m -s "$W6/antennanp_r90_d.spice" -l "$D/antennanp_r90.gds" -c antennanp_r90 -w "$W6/antd"
    check "ihp: -m -D on D cards"                   0 "$SAK" -m -D dantenna,dpantenna -s "$W6/antennanp_r90_d.spice" -l "$D/antennanp_r90.gds" -c antennanp_r90 -w "$W6/antd_d"
}
# -N: a setup file that deletes the W comparison of sg13_lv_nmos lets an NMOS of twice the W pass, so it comes after the PDK setup
printf '%s\n' 'catch {property "-circuit1 sg13_lv_nmos" delete w}' 'catch {property "-circuit2 sg13_lv_nmos" delete w}' > "$W6/nmos_no_w.tcl"
mutate nmosw "$D/$CELL.spice" "$W6/nmos_w.spice" 's/^XN0 Y A VSS VSS sg13_lv_nmos w=740.00n/XN0 Y A VSS VSS sg13_lv_nmos w=1.48u/' && {
    check "ihp: -m NMOS of twice the W fails"       1 "$SAK" -m -s "$W6/nmos_w.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/nw"
    check "ihp: -m -N without the W comparison"     0 "$SAK" -m -N "$W6/nmos_no_w.tcl" -s "$W6/nmos_w.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/nw_n"
}
# an error in the -N file, which Netgen only warns about in its log, fails the run
printf '%s\n' 'error boom' > "$W6/broken.tcl"
check "ihp: -m -N with an error in the file fails"  1 "$SAK" -m -N "$W6/broken.tcl" -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/nb"
check "ihp: --json -m -N with an error gives findings with a note" 0 bash -c "PATH='$(dirname "$SAK")':\"\$PATH\" '$SAK' --json -m -N '$W6/broken.tcl' -s '$D/$CELL.spice' -l '$D/$CELL.gds' -c '$CELL' -w '$W6/nb_json' 2> /dev/null | python3 -c 'import json, sys; o = json.load(sys.stdin); sys.exit(not (o[\"status\"] == \"findings\" and any(\"-N file\" in n for n in o.get(\"notes\", []))))'"
# guards of the new options, and -b dropping the engine of an option
check "guard: -H without Magic"                     3 "$SAK" -k -H -s "$D/invchain.cdl" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -J without KLayout"                   3 "$SAK" -m -J VSS,VSS2 -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -J with one net"                      3 "$SAK" -k -J VSS -s "$D/invchain.cdl" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -J with an empty name"                3 "$SAK" -k -J VSS, -s "$D/invchain.cdl" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: empty -F"                             3 "$SAK" -m -F "" -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -F name with a blank"                 3 "$SAK" -m -F "inv_psd, x" -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -F name with a backslash"             3 "$SAK" -m -F 'inv_psd\' -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -F pattern matches the top cell"      3 "$SAK" -m -F "invchain*" -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -F with a MAG layout"                 7 "$SAK" -m -F x -s "$D/$CELL.spice" -l "$D/$CELL.mag" -c "$CELL" -w "$W6/g"
check "guard: -B without Magic"                     3 "$SAK" -k -B sg13g2_inv_1 -s "$D/invchain.cdl" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -B with an empty name"                3 "$SAK" -m -B sg13g2_inv_1, -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -D with a blank"                      3 "$SAK" -m -D "dantenna, dpantenna" -s "$D/invchain.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -B with a Verilog netlist"            7 "$SAK" -m -B sg13g2_inv_1 -s "$D/invchain.v" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -B cell in neither netlist"           3 "$SAK" -m -H -B no_such_cell -s "$W6/invchain_bb.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g_bb"
check "guard: a repeated -B checks every name"      3 "$SAK" -m -H -B no_such_cell -B sg13g2_inv_1 -s "$W6/invchain_bb.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g_bb2"
check "guard: -B without -H"                        3 "$SAK" -m -B sg13g2_inv_1 -s "$W6/invchain_bb.spice" -l "$D/invchain.gds" -c invchain -w "$W6/g"
check "guard: -N file not found"                    0 bash -c "'$SAK' -m -N '$W6/missing.tcl' -s '$D/$CELL.spice' -l '$D/$CELL.gds' -c '$CELL' -w '$W6/g' > '$W6/n_missing.log' 2>&1; [ \$? -eq 2 ] && grep -q -- '-N file <.*missing.tcl> not found' '$W6/n_missing.log'"
: > "$W6/brace{d}.tcl"
check "guard: -N path with a brace"                 3 "$SAK" -m -N "$W6/brace{d}.tcl" -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/g"
mkdir -p "$W6/dir{b}"
: > "$W6/dir{b}/x.tcl"
check "guard: -N in a directory with a brace"       3 bash -c "cd '$W6/dir{b}' && '$SAK' -m -N x.tcl -s '$D/$CELL.spice' -l '$D/$CELL.gds' -c '$CELL' -w '$W6/g'"
check "guard: -N given twice"                       3 "$SAK" -m -N "$W6/nmos_no_w.tcl" -N "$W6/nmos_no_w.tcl" -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W6/g"
check "ihp: -b CDL drops Magic and ignores -H"      0 bash -c "'$SAK' -b -H -s '$D/invchain.cdl' -l '$D/invchain.gds' -c invchain -w '$W6/b_h' > '$W6/b_h.log' 2>&1 && grep -q 'so they are ignored' '$W6/b_h.log'"
check "ihp: -b CDL drops Magic and ignores -B, -D and -N" 0 bash -c "'$SAK' -b -B sg13g2_inv_1 -D dantenna -N '$W6/nmos_no_w.tcl' -s '$D/invchain.cdl' -l '$D/invchain.gds' -c invchain -w '$W6/b_bdn' > '$W6/b_bdn.log' 2>&1 && grep -q -- '-B, -D and -N apply to Magic+Netgen LVS, which does not run, so they are ignored' '$W6/b_bdn.log'"

# verdict: a stand-in for netgen writes a given report, for results an inverter cannot provoke
W7=$WORKDIR/ihp_verdict
mkdir -p "$W7/bin"
cat > "$W7/bin/netgen" <<'EOF'
#!/bin/sh
# stand-in for netgen: writes $NETGEN_REPORT into the report file, which is the last argument
for arg in "$@"; do report=$arg; done
printf '%s\n' "$NETGEN_REPORT" > "$report"
EOF
chmod +x "$W7/bin/netgen"
verdict() {
    local name=$1
    local expect=$2
    local text=$3
    check "verdict: $name" "$expect" env PATH="$W7/bin:$PATH" NETGEN_REPORT="$text" \
        "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W7"
}
verdict "match"                            0 $'Final result: Circuits match uniquely.\n.'
verdict "match with port errors"           1 'Final result: Circuits match uniquely with port errors.'
verdict "no match"                         1 'Final result: Netlists do not match.'
verdict "failed pin matching"              1 'Final result: Top level cell failed pin matching.'
verdict "subcell failed matching"          1 'Final result: Subcell(s) failed matching.'
verdict "property errors in the top cell"  1 $'Final result: Circuits match uniquely.\nProperty errors were found.'
verdict "property errors in a subcell"     1 $'Final result: Circuits match uniquely.\n.\n\nThe following cells had property errors:\n sg13_lv_nmos'
verdict "report without a final result"    1 $'Subcircuit summary:\nNetlists match uniquely.'

# guard checks (invalid input combinations a designer should not use)
check "guard: no arguments"                3 "$SAK"
check "guard: nonexistent cellname"        2 "$SAK" -m does_not_exist_42
check "guard: -s without -l and -c"        4 "$SAK" -s "$D/$CELL.spice"
check "guard: missing netlist file"        2 "$SAK" -m -s "$W/missing.spice" -l "$D/$CELL.gds" -c "$CELL"
check "guard: unknown -s file format"      7 "$SAK" -m -s "$W/bad.xyz" -l "$D/$CELL.gds" -c "$CELL"
check "guard: unknown -l file format"      7 "$SAK" -m -s "$D/$CELL.spice" -l "$W/bad.xyz" -c "$CELL"
check "guard: -k with SPICE netlist"       7 "$SAK" -k -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "guard: -m with CDL netlist"         7 "$SAK" -m -s "$D/$CELL.cdl"   -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "guard: -k with MAG layout"          7 "$SAK" -k -s "$D/$CELL.cdl"   -l "$D/$CELL.mag" -c "$CELL" -w "$W"
check "guard: -k with Verilog netlist"     7 "$SAK" -k -s "$D/dummy.v"     -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "guard: GDS top cell name mismatch"  5 "$SAK" -m -s "$D/$CELL.spice" -l "$D/${CELL}_wrongtop.gds" -c "$CELL" -w "$W"
check "guard: PDK_ROOT not set"            4 env PDK_ROOT= "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL"
check "guard: PDK not set"                 4 env PDK= "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL"
check "guard: PDKPATH not set"             4 env PDKPATH= "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL"
check "guard: STD_CELL_LIBRARY not set"    4 env STD_CELL_LIBRARY= "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL"
check "guard: unsupported PDK"             6 env PDK=nonexistent_pdk "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL"
check "guard: magic not in PATH"           8 env PATH=/usr/bin:/bin "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL"

# long options: parse_options must turn every one into its letter with the same value, which the debug output shows. Without PDK the runs stop after the flags.
SHORT=$(env PDK= "$SAK" -d -H -F 'a b' -B c1,c2 -D d1 -N x.tcl -J n1,n2 -W -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W" 2>&1); RC_SHORT=$?
LONG=$(env PDK= "$SAK" --debug --hierarchical --flatten 'a b' --black-box c1,c2 --diode-models d1 --netgen-setup x.tcl --join-nets n1,n2 --wrapper --schematic "$D/$CELL.spice" --layout "$D/$CELL.gds" --cell "$CELL" --workdir "$W" 2>&1); RC_LONG=$?
LONG_EQ=$(env PDK= "$SAK" --debug --hierarchical --flatten='a b' --black-box=c1,c2 --diode-models=d1 --netgen-setup=x.tcl --join-nets=n1,n2 --wrapper --schematic="$D/$CELL.spice" --layout="$D/$CELL.gds" --cell="$CELL" --workdir="$W" 2>&1); RC_EQ=$?
check "long options: same flags as the letters" 0 [ "$RC_SHORT/$SHORT" = "4/$LONG" ]
check "long options: --name=value form"         0 [ "$RC_LONG/$LONG" = "$RC_EQ/$LONG_EQ" ]
check "long options: mixed LVS run"        0 "$SAK" --engine klayout -s "$D/$CELL.cdl" --layout="$D/$CELL.gds" --cell "$CELL" -w "$W"
# --engine has no letter of its own. With the tools missing in PATH, the message names the first tool of the selected engine, which must be the one of the engine letter.
for pair in -m:magic -k:klayout; do
    SHORT=$(env PATH=/usr/bin:/bin "$SAK" "${pair%%:*}" -s "$D/inv.sch" -l "$D/$CELL.gds" -c "$CELL" -w "$W" 2>&1)
    LONG=$(env PATH=/usr/bin:/bin "$SAK" --engine "${pair#*:}" -s "$D/inv.sch" -l "$D/$CELL.gds" -c "$CELL" -w "$W" 2>&1)
    check "long options: --engine ${pair#*:} is ${pair%%:*}" 0 [ "$SHORT" = "$LONG" ]
done
# both engines: with stand-ins for the tools of Magic, KLayout is the missing one
mkdir -p "$W/fake"
for tool in magic netgen; do printf '#!/bin/sh\nexit 0\n' > "$W/fake/$tool"; chmod +x "$W/fake/$tool"; done
for engine in magic,klayout klayout,magic; do
    check "long options: --engine $engine needs KLayout too" 0 bash -c "env PATH='$W/fake':/usr/bin:/bin '$SAK' --engine $engine -s '$D/inv.sch' -l '$D/$CELL.gds' -c '$CELL' -w '$W' 2>&1 | grep -qi klayout"
done
check "long options: --help"                    0 "$SAK" --help
check "guard: unknown long option"         3 "$SAK" --no-such-option x
check "guard: abbreviated long option"     3 "$SAK" --work "$W" x
check "guard: long option without value"   3 "$SAK" --workdir
check "guard: value for a long flag"       3 "$SAK" --debug=1 x
check "guard: long option behind the cell" 3 "$SAK" x --debug
check "guard: letter then a dash"           3 "$SAK" -d-debug x
check "guard: --engine without value"      3 "$SAK" --engine
check "guard: unknown engine"              3 "$SAK" --engine nosuch x
# a letter the script does not know (a newer one on an older image), one without its value or one behind the cell name stops the run
check "guard: unknown letter"              3 "$SAK" -x -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "guard: unknown letter is named"     0 bash -c "'$SAK' -x -m -s '$D/$CELL.spice' -l '$D/$CELL.gds' -c '$CELL' -w '$W' 2>&1 | grep -q -F 'Unknown option -x'"
check "guard: letter without its value"    0 bash -c "out=\$('$SAK' -w 2>&1); [ \$? -eq 3 ] && printf '%s' \"\$out\" | grep -q -F 'Option -w needs a value'"
check "guard: letter behind the cell"      3 bash -c "cd '$W/auto' && '$SAK' -m '$CELL' -k"
check "guard: letter behind it is named"   0 bash -c "cd '$W/auto' && '$SAK' -m '$CELL' -k 2>&1 | grep -q -F 'Option -k must be placed before the cell name'"
check "guard: --json names the letter"     0 bash -c "'$SAK' --json -x -m -s '$D/$CELL.spice' -l '$D/$CELL.gds' -c '$CELL' -w '$W' 2> /dev/null | python3 -c 'import json, sys; o = json.load(sys.stdin); sys.exit(not (o[\"status\"] == \"error\" and o[\"exit_code\"] == 3 and \"-x\" in o[\"error\"]))'"

# a run that produces no result has to end with exit 5, not with a verdict
mkdir -p "$W/abort"
echo "this is not a GDS file" > "$W/abort/$CELL.gds"
printf '.subckt other_cell A B\n.ends\n' > "$W/abort/other.spice"
printf '.SUBCKT other_cell A B\n.ENDS\n' > "$W/abort/other.cdl"
check "abort: -k unreadable GDS"               5 "$SAK" -k -s "$D/$CELL.cdl"       -l "$W/abort/$CELL.gds" -c "$CELL" -w "$W/abort"
check "abort: -m netlist without the top cell" 5 "$SAK" -m -s "$W/abort/other.spice" -l "$D/$CELL.gds"     -c "$CELL" -w "$W/abort"
check "abort: -k netlist without the top cell" 5 "$SAK" -k -s "$W/abort/other.cdl"   -l "$D/$CELL.gds"     -c "$CELL" -w "$W/abort"

# ============================================================================
# ihp-sg13cmos5l
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13cmos5l > /dev/null 2>&1

D=$DIR/ihp-sg13cmos5l
CELL=sg13cmos5l_inv_1
W=$WORKDIR/cmos5l
mkdir -p "$W"

check "cmos5l: -m SPICE + GDS"             0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "cmos5l: -k CDL + GDS"               0 "$SAK" -k -s "$D/$CELL.cdl"   -l "$D/$CELL.gds" -c "$CELL" -w "$W"

# same netlist notation as ihp-sg13g2, SED_SPICE and SED_CDL are reused
SPICE=$D/$CELL.spice
CDL=$D/$CELL.cdl
PORT=Y
lvs_error_classes "cmos5l" "w port"
mutate mm_ok "$SPICE" "$W/classes/mm_ok.spice" '/^X/s/$/ mm_ok=1/' &&
    check "cmos5l: -m SPICE with mm_ok=1"  0 "$SAK" -m -s "$W/classes/mm_ok.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W/classes"
lvs_schematic "cmos5l" 's/^w=0.74u$/w=1.48u/'

lvs_coil "cmos5l"

# cap_cmomf: Magic extracts the cell of a MoM capacitor from its "device" property, so the flat mode has to keep that cell.
# mom holds it in the top cell, momh two levels down in mommid.
for c in mom momh; do
    check "cmos5l: -m MoM capacitor $c.mag"       0 "$SAK" -m -s "$D/$c.spice" -l "$D/$c.mag" -c "$c" -w "$W/mom"
    check "cmos5l: $c keeps the cap_cmomf"        0 grep -q '^X0 .* cap_cmomf ' "$W/mom/$c.magic.lvs/$c.ext.spc"
done
check "cmos5l: momh flattens mommid"          0 bash -c "! grep -qi '^\.subckt mommid ' '$W/mom/momh.magic.lvs/momh.ext.spc'"
mkdir -p "$W/mom/wide"
mutate w "$D/mom.spice" "$W/mom/wide/mom.spice" 's/w=5e-6/w=10e-6/' &&
    check "cmos5l: -m MoM capacitor of twice the width" 1 "$SAK" -m -s "$W/mom/wide/mom.spice" -l "$D/mom.mag" -c mom -w "$W/mom/wide"
check "cmos5l: twice the width is a property error" 0 bash -c "grep -q '^Final result: Circuits match uniquely\\.\$' '$W/mom/wide/mom.magic.lvs/mom.lvs.out' && grep -q '^Property errors were found\\.' '$W/mom/wide/mom.magic.lvs/mom.lvs.out'"
check "cmos5l: -m -H MoM capacitor mom.mag"     0 "$SAK" -m -H -s "$D/mom.spice" -l "$D/mom.mag" -c mom -w "$W/mom/H"
# read-only files, as a PDK library cell or a .mag that another Magic has locked: Magic takes no property on such a cell until it is made writeable
mkdir -p "$W/mom/ro"
cp "$D"/mom.mag "$D"/cap_cmomf_UHRM2R.mag "$W/mom/ro/" && chmod a-w "$W/mom/ro"/*.mag
check "cmos5l: -m MoM capacitor, read-only .mag" 0 "$SAK" -m -s "$D/mom.spice" -l "$W/mom/ro/mom.mag" -c mom -w "$W/mom/ro/run"
# the capacitor cell itself as the top cell is flattened as before, so the layout netlist has no device and the run gives a verdict
printf '.subckt cap_cmomf_UHRM2R c1 c2\nXC1 c1 c2 cap_cmomf w=5e-6 l=5e-6 mmin=1 mmax=4 subblock=0 m=1 mm_ok=1\n.ends\n' > "$W/mom/cap.spice"
check "cmos5l: -m capacitor cell as the top cell" 1 "$SAK" -m -s "$W/mom/cap.spice" -l "$D/cap_cmomf_UHRM2R.mag" -c cap_cmomf_UHRM2R -w "$W/mom/top"
# cap_cmomi as a KLayout PCell read from GDS (momkl.gds): Magic 8.3.720 extracts it through SG13_dev::cap_cmomi_extract of the PDK, not from a "device" property,
# so the flat mode has to keep that cell as well
check "cmos5l: -m KLayout PCell momkl.gds"        0 "$SAK" -m -s "$D/momkl.spice" -l "$D/momkl.gds" -c momkl -w "$W/mom/kl"
check "cmos5l: momkl keeps the cap_cmomi"         0 grep -q '^X0 .* cap_cmomi ' "$W/mom/kl/momkl.magic.lvs/momkl.ext.spc"
mkdir -p "$W/mom/klwide"
mutate w "$D/momkl.spice" "$W/mom/klwide/momkl.spice" 's/w=5e-6/w=10e-6/' &&
    check "cmos5l: -m KLayout PCell of twice the width" 1 "$SAK" -m -s "$W/mom/klwide/momkl.spice" -l "$D/momkl.gds" -c momkl -w "$W/mom/klwide"
check "cmos5l: twice the PCell width is a property error" 0 bash -c "grep -q '^Final result: Circuits match uniquely\\.\$' '$W/mom/klwide/momkl.magic.lvs/momkl.lvs.out' && grep -q '^Property errors were found\\.' '$W/mom/klwide/momkl.magic.lvs/momkl.lvs.out'"

# ============================================================================
# gf180mcuD
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh gf180mcuD > /dev/null 2>&1

D=$DIR/gf180mcuD
CELL=gf180mcu_fd_sc_mcu7t5v0__inv_1
W=$WORKDIR/gf180
mkdir -p "$W"

check "gf180: -m SPICE + GDS"              0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "gf180: -k CDL + GDS"                0 "$SAK" -k -s "$D/$CELL.cdl"   -l "$D/$CELL.gds" -c "$CELL" -w "$W"
check "gf180: -k names the well pins without a label" 0 grep -q "^\[WARNING\] KLayout: .* not compared: VNW VPW\$" "$LOG"

SPICE=$D/$CELL.spice
CDL=$D/$CELL.cdl
PORT=ZN
SED_SPICE=([w]='s/W=8.2e-07/W=1.64e-06/' [l]='s/L=6e-07/L=1.2e-06/' [m]='/nfet/s/$/ m=2/' [model]='s/nfet_05v0/nfet_03v3/')
SED_CDL=([w]='s/W=8.2e-07/W=1.64e-06/' [l]='s/L=6e-07/L=1.2e-06/' [m]='/nfet/s/$/ m=2/' [model]='s/nfet_05v0/nfet_03v3/')
lvs_error_classes "gf180" "w port"
# the decks of gf180mcuD and sky130A pair the nets by their connections only, so swapped pins show only in the port names
mutate pins "$CDL" "$W/pins.cdl" 's/\bI\b/Z_tmp/g; s/\bZN\b/I/g; s/\bZ_tmp\b/ZN/g' &&
    check "gf180: -k input and output swapped" 1 "$SAK" -k -s "$W/pins.cdl" -l "$D/$CELL.gds" -c "$CELL" -w "$W/pins"
lvs_schematic "gf180" 's/^W=0.82u$/W=1.64u/'

# npn_05p00x05p00 is a library cell with the property "device primitive" that labels its four pins twelve times. The flat mode extracts it from its layers.
check "gf180: -m npn library cell npnt.mag"      0 "$SAK" -m -s "$D/npnt.spice" -l "$D/npnt.mag" -c npnt -w "$W/npn"
check "gf180: npn stays a four-pin device"       0 bash -c "grep -q '^X0 C B E S npn_05p00x05p00\$' '$W/npn/npnt.magic.lvs/npnt.ext.spc' && [ \$(grep -c 'npn_05p00x05p00' '$W/npn/npnt.magic.lvs/npnt.ext.spc') -eq 1 ]"

# an NMOS with 4 fingers: one device with nf=4 in the schematic, four parallel devices in the layout, which the KLayout
# deck folds into one only with combine=true. With the width doubled both engines still have to fail.
W8=$W/nf4
mkdir -p "$W8/wide"
check "gf180: -k xschem schematic with 4 fingers + GDS" 0 "$SAK" -k -s "$D/nf4.sch" -l "$D/nf4.gds" -c nf4 -w "$W8"
check "gf180: -m xschem schematic with 4 fingers + GDS" 0 "$SAK" -m -s "$D/nf4.sch" -l "$D/nf4.gds" -c nf4 -w "$W8"
if mutate w "$D/nf4.sch" "$W8/wide/nf4.sch" 's/^W=1.68u$/W=3.36u/'; then
    check "gf180: -k 4 fingers with the width doubled" 1 "$SAK" -k -s "$W8/wide/nf4.sch" -l "$D/nf4.gds" -c nf4 -w "$W8/wide"
    check "gf180: -m 4 fingers with the width doubled" 1 "$SAK" -m -s "$W8/wide/nf4.sch" -l "$D/nf4.gds" -c nf4 -w "$W8/wide"
fi
# combine also folds series resistors across a net that is no pin, so the labelled tap of a resistor string has to stay one
check "gf180: -k resistor string with a labelled tap" 0 "$SAK" -k -s "$D/rdiv.cdl" -l "$D/rdiv.gds" -c rdiv -w "$W8"

# verdict of -W: a stand-in for klayout, which the gf180mcu path calls directly, replays the report of the ihp wrapper run above,
# whole and changed. A report without the pair of the top cell, or one that ends inside its cross-reference section, has to fail.
# The wrapper report holds the top pair only, so the pair is renamed to stand for the pairs a cut-off chip report keeps.
W9=$W/replay
mkdir -p "$W9/bin"
cat > "$W9/bin/klayout" <<'EOF'
#!/bin/sh
# stand-in for klayout: copies $KLAYOUT_REPORT to the report=<file> it is given
for arg in "$@"; do
    case $arg in report=*) cp "$KLAYOUT_REPORT" "${arg#report=}" ;; esac
done
EOF
chmod +x "$W9/bin/klayout"
REP=$(find "$W6/wrap_ok" -name '*.lvsdb' | head -n 1)
head -n -1 "$REP" > "$W9/cut_after_top.lvsdb"
sed 's/^ X(invchain_wrap / X(other /' "$REP" > "$W9/other_top.lvsdb"
head -n -1 "$W9/other_top.lvsdb" > "$W9/cut_before_top.lvsdb"
replay() {
    check "verdict -W: $1" "$2" env PATH="$W9/bin:$PATH" KLAYOUT_REPORT="$3" \
        "$SAK" -k -W -s "$W6/invchain_wrap.cdl" -l "$DIR/ihp-sg13g2/invchain_wrap.gds" -c invchain_wrap -w "$W9"
}
replay "the whole report of the wrapper run"            0 "$REP"
replay "a report cut off after the pair of the top cell"  1 "$W9/cut_after_top.lvsdb"
replay "a report without the pair of the top cell"      1 "$W9/other_top.lvsdb"
replay "a report cut off before the pair of the top cell" 1 "$W9/cut_before_top.lvsdb"
# error entries before the first pair belong to no circuit and print on one line: a line break, a tab and a control byte as a blank, octal UTF-8 bytes decoded
cat > "$W9/log_entry.txt" <<'EOF'
 L(
  M(E B('Circuits other and OTHER could not be compared because the following subcircuits failed to compare:\n  B: INV'))
  M(E B('Net a\tb\001c \\x\303\244'))
 )
EOF
awk -v f="$W9/log_entry.txt" '{ print } /^Z\(/ && !d { while ((getline l < f) > 0) print l; d = 1 }' "$REP" > "$W9/log_entry.lvsdb"
check "verdict -W: entries before the first pair fail and print unescaped on one line" 0 bash -c "env PATH='$W9/bin':\"\$PATH\" KLAYOUT_REPORT='$W9/log_entry.lvsdb' '$SAK' -k -W -s '$W6/invchain_wrap.cdl' -l '$DIR/ihp-sg13g2/invchain_wrap.gds' -c invchain_wrap -w '$W9' > '$W9/log_entry.log' 2>&1; [ \$? -eq 1 ] && grep -q -F 'not matched: Circuits other and OTHER could not be compared because the following subcircuits failed to compare: B: INV' '$W9/log_entry.log' && grep -q -F 'not matched: Net a b c \x' '$W9/log_entry.log' && ! grep -q 303244 '$W9/log_entry.log'"

# ============================================================================
# sky130A
# note: the Magic+Netgen run for a .sch schematic and a .mag layout is covered by test 055
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1

D=$DIR/sky130A
CELL=sky130_fd_sc_hd__inv_1
W=$WORKDIR/sky130
mkdir -p "$W"

check "sky130: -m SPICE + GDS"             0 "$SAK" -m -s "$D/$CELL.spice" -l "$D/$CELL.gds" -c "$CELL" -w "$W"

# KNOWN ISSUE: the sky130.lvs KLayout deck reads all schematic device classes
# upper-case while the layout classes are lower-case, so the compare never
# matches (checked with a hand-verified identical netlist). The run itself and
# the result handling of sak-lvs.sh are correct. Report this as known instead
# of failing, and celebrate when an updated PDK fixes it.
# see issue: https://github.com/fossi-foundation/open-pdks/issues/531
echo "==== TEST: sky130: -k CDL + GDS (known upstream deck issue)" >> "$LOG"
"$SAK" -k -s "$D/$CELL.cdl" -l "$D/$CELL.gds" -c "$CELL" -w "$W" >> "$LOG" 2>&1
rc=$?
if [ "$rc" -eq 0 ]; then
    PASS=$((PASS+1))
    # worth surfacing on the console: the known-issue handling can now be removed
    echo "[INFO] sky130: -k CDL + GDS passed, the upstream sky130.lvs deck got fixed."
elif [ "$rc" -eq 1 ]; then
    KNOWN=$((KNOWN+1))
    report "[KNOWN] sky130: -k reports mismatch due to the upstream sky130.lvs deck issue (not counted as failure)" 0
else
    FAIL=$((FAIL+1))
    report "[FAIL] sky130: -k CDL + GDS (exit $rc, expected 0 or the known mismatch 1)" 1
fi

# netlist as xschem writes it (subcircuit calls, W and L in micrometers), also the base of the -k error classes
check "sky130: -k xschem-style CDL + GDS"  0 "$SAK" -k -s "$D/${CELL}_xschem.cdl" -l "$D/$CELL.gds" -c "$CELL" -w "$W"

SPICE=$D/$CELL.spice
CDL=$D/${CELL}_xschem.cdl
PORT=Y
SED_SPICE=([w]='s/w=650000u/w=1.3e+06u/' [l]='0,/l=150000u/s//l=300000u/' [m]='/nfet/s/$/ m=2/' [model]='s/nfet_01v8 /nfet_01v8_lvt /')
SED_CDL=([w]='s/W=0.65/W=1.3/' [l]='0,/L=0.15/s//L=0.3/' [m]='0,/m=1/s//m=2/' [model]='s/nfet_01v8 /nfet_01v8_lvt /')
lvs_error_classes "sky130" "w port"
mutate pins "$CDL" "$W/pins.cdl" 's/\bA\b/Y_tmp/g; s/\bY\b/A/g; s/\bY_tmp\b/Y/g' &&
    check "sky130: -k input and output swapped" 1 "$SAK" -k -s "$W/pins.cdl" -l "$D/$CELL.gds" -c "$CELL" -w "$W/pins"
# two equal inverters with two labels per signal net, which KLayout pairs crosswise
check "sky130: -k symmetric circuit"       0 "$SAK" -k -s "$D/invpair.cdl" -l "$D/invpair.gds" -c invpair -w "$W/pair"
mutate pins "$D/invpair.cdl" "$W/pair_in.cdl" 's/\bA1\b/A_tmp/g; s/\bA2\b/A1/g; s/\bA_tmp\b/A2/g' && echo ".include '$W/pair_in.cdl'" > "$W/invpair_in.cdl" &&
    check "sky130: -k its inputs swapped, in an included file" 1 "$SAK" -k -s "$W/invpair_in.cdl" -l "$D/invpair.gds" -c invpair -w "$W/pair_in"
lvs_schematic "sky130" 's/^W=0.65$/W=1.3/'

# -B with cells that have devices Magic does not extract: box_prim holds a capacitor with the property "device primitive", box_lef is a LEF view
CAP=sky130_fd_pr__cap_vpp_02p4x04p6_m1m2_noshield
mkdir -p "$W/box"
cat > "$W/box/write.tcl" <<EOT
crashbackups stop
addpath $PDKPATH/libs.ref/sky130_fd_pr/mag
proc wire {layer x y w pin} {box values \$x \$y [expr \$x+\$w] [expr \$y+\$w]; paint \$layer; label \$pin c \$layer; port make}
load box_prim; box values 0 0 0 0; getcell $CAP child 0 0 parent 0 0; wire metal2 172 2110 22 A; wire metal2 116 2781 22 B; save box_prim
load box_lef; wire metal4 0 0 400 A; wire metal4 2000 0 400 B; property LEFview TRUE; save box_lef
load box_top; box values 0 0 0 0; getcell box_prim child 0 0 parent 0 0; getcell box_lef child 0 0 parent 9000 0
wire metal2 172 2110 22 P; wire metal2 116 2781 22 N; wire metal4 9000 0 400 Q; wire metal4 11000 0 400 R; save box_top
quit -noprompt
EOT
(cd "$W/box" && magic -dnull -noconsole -rcfile "$PDKPATH/libs.tech/magic/$PDK.magicrc" write.tcl > write.log 2>&1 < /dev/null)
for c in "0 P N Q R" "1 N P Q R" "1 P N R Q"; do
    read -r rc p n q r <<< "$c"
    printf '.subckt box_top P N Q R\nX1 %s %s box_prim\nX2 %s %s box_lef\n.ends\n.subckt box_prim A B\nX1 A B VSUBS %s\n.ends\n.subckt box_lef A B\nR1 A B 100\n.ends\n' "$p" "$n" "$q" "$r" "$CAP" > "$W/box/box_top.spice"
    check "sky130: -m -H -B a cell with a primitive device and a LEF view, pins $p $n $q $r" "$rc" "$SAK" -m -H -B box_prim,box_lef -s "$W/box/box_top.spice" -l "$W/box/box_top.mag" -c box_top -w "$W/box"
done

# ============================================================================
# summary
# ============================================================================

if [ "$FAIL" -ne 0 ]; then
    echo "[ERROR] Test <sak-lvs.sh regression> FAILED! $PASS passed, $FAIL failed. Check the log file $LOG for details."
    exit 1
else
    echo "[INFO] Test <sak-lvs.sh regression> passed ($PASS checks, $KNOWN known issue(s))."
    exit 0
fi
