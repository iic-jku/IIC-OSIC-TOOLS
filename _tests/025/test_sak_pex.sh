#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Smoke/regression test for sak-pex.sh.
#
# Runs PEX on a standard cell inverter in all supported PDKs (sky130A,
# gf180mcuD, ihp-sg13g2, ihp-sg13cmos5l), covers all PEX modes (C-decoupled,
# C-coupled, full-RC incl. the -t/-r/-y extresist overrides), the subcircuit
# handling (-s/-n), the capacitance threshold (-c), the input variants (.mag/.gds/.klay.gds, gzipped layouts,
# positional auto-derive), the kpex 2.5D engine (-k, with -S/-R/-g), and checks
# that invalid combinations are caught with the documented exit codes. Netlist
# content is verified where deterministic (header, subcircuit wrapper, devices).
#
# The test data in this directory is derived from the standard cell libraries
# of the installed PDKs (see README.md).
#
# Set SAK_PEX=<path> to test a not-yet-installed version of the script.
#
# Only the verdict is printed on the console; the per-case results and the full
# command output go into the log. Set SAK_TEST_VERBOSE=1 to see every case.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/025
LOG=$WORKDIR/sak_pex_test.log
mkdir -p "$WORKDIR"
: > "$LOG"

# allow testing a not-yet-installed script version, resolve to an absolute path
SAK_PEX=${SAK_PEX:-sak-pex.sh}
SAK=$(command -v "$SAK_PEX")
if [ -z "$SAK" ]; then
    echo "[ERROR] Test <sak-pex.sh regression> FAILED! <$SAK_PEX> not found. Check the log file $LOG for details."
    exit 1
fi

PASS=0
FAIL=0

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
# file for the format guard check
echo "dummy" > "$W/bad.xyz"

# default C-coupled extraction plus netlist and cleanup checks
check "ihp: default (C-coupled) GDS"       0 "$SAK" -w "$W" "$D/$CELL.gds"
NL=$W/$CELL.pex.spice
check "ihp: netlist starts with header"    0 bash -c "head -1 '$NL' | grep -q '^\* PEX produced on'"
check "ihp: netlist has .subckt $CELL"     0 bash -c "grep -qi '^\.subckt $CELL ' '$NL'"
check "ihp: netlist contains devices"      0 bash -c "grep -q '^X0 ' '$NL' && grep -q '^C0 ' '$NL'"
check "ihp: no .ext leftovers"             0 bash -c "! ls '$W'/*.ext 2>/dev/null"
check "ihp: no .tmp netlist leftover"      0 bash -c "[ ! -f '$NL.tmp' ]"
check "ihp: no tcl script leftover"        0 bash -c "! ls '$W'/pex_*.tcl 2>/dev/null"
check "ihp: magic log written"             0 bash -c "[ -s '$W/$CELL.pex.log' ]"

# PEX modes
check "ihp: -m 1 C-decoupled"              0 "$SAK" -m 1 -w "$W" "$D/$CELL.gds"
check "ihp: -m 1 header notes m=1"         0 bash -c "head -1 '$NL' | grep -q 'with m=1'"
check "ihp: -m 3 full-RC"                  0 "$SAK" -m 3 -w "$W" "$D/$CELL.gds"
check "ihp: -m 3 header notes extresist"   0 bash -c "head -1 '$NL' | grep -q 'extresist threshold'"
check "ihp: -m 3 no .nodes/.sim leftovers" 0 bash -c "! ls '$W'/*.nodes '$W'/*.sim 2>/dev/null"
check "ihp: -m 3 with -t/-r/-y overrides"  0 "$SAK" -m 3 -t 5000 -r 500 -y 2 -w "$W" "$D/$CELL.gds"
check "ihp: custom extresist in header"    0 bash -c "head -1 '$NL' | grep -q 'threshold=5000 mOhm, minres=500 mOhm, mindelay=2 ps'"
check "ihp: repeated flag, last wins"      0 "$SAK" -m 1 -m 2 -w "$W" "$D/$CELL.gds"
check "ihp: last-wins header notes m=2"    0 bash -c "head -1 '$NL' | grep -q 'with m=2'"

# capacitance threshold (-c): an explicit 0.01 fF gives the default netlist, 1000 fF drops every capacitor of the inverter
check "ihp: default run for -c"            0 "$SAK" -w "$W" "$D/$CELL.gds"
check "ihp: default header notes cthresh"  0 bash -c "head -1 '$NL' | grep -q 'with m=2 and s=1 (cthresh=0.01 fF)$' && tail -n +2 '$NL' > '$W/default_body.spice'"
check "ihp: -c 0.01 run"                   0 "$SAK" -c 0.01 -w "$W" "$D/$CELL.gds"
check "ihp: -c 0.01 gives the default"     0 bash -c "grep -q '^C0 ' '$NL' && tail -n +2 '$NL' | cmp -s - '$W/default_body.spice'"
check "ihp: -c 1000 run"                   0 "$SAK" -c 1000 -w "$W" "$D/$CELL.gds"
check "ihp: -c 1000 drops all capacitors"  0 bash -c "head -1 '$NL' | grep -q '(cthresh=1000 fF)$' && grep -q '^X0 ' '$NL' && ! grep -q '^C' '$NL'"
# a word as threshold also drops every capacitor in Magic, so 0.1 fF has to keep some and drop some
check "ihp: -c 0.1 run"                    0 "$SAK" -c 0.1 -w "$W" "$D/$CELL.gds"
check "ihp: -c 0.1 keeps C >= 0.1 fF only" 0 bash -c "n=\$(grep -c '^C' '$NL'); [ \$n -gt 0 ] && [ \$n -lt \$(grep -c '^C' '$W/default_body.spice') ] && awk '/^C/ { v = \$4; sub(/f\$/, \"\", v); if (v + 0 < 0.1) bad = 1 } END { exit bad }' '$NL'"
check "ihp: -c 0 run"                      0 "$SAK" -c 0 -w "$W" "$D/$CELL.gds"
check "ihp: -m 3 -c 0.5 run"               0 "$SAK" -m 3 -c 0.5 -w "$W" "$D/$CELL.gds"
check "ihp: -m 3 header notes both"        0 bash -c "head -1 '$NL' | grep -q '(cthresh=0.5 fF, extresist threshold=10000 mOhm, minres=1000 mOhm, mindelay=1 ps)$'"

# subcircuit handling
check "ihp: -s 0 run"                      0 "$SAK" -s 0 -w "$W" "$D/$CELL.gds"
check "ihp: -s 0 strips .subckt/.ends"     0 bash -c "! grep -qiE '^\.(subckt|ends)' '$NL'"
check "ihp: -s 0 keeps devices and caps"   0 bash -c "grep -q '^X0 ' '$NL' && grep -q '^C0 ' '$NL'"
check "ihp: -n renames the subcircuit"     0 "$SAK" -n my_inv_pex -w "$W" "$D/$CELL.gds"
check "ihp: .subckt is my_inv_pex"         0 bash -c "grep -qi '^\.subckt my_inv_pex ' '$NL'"
check "ihp: -s 0 -n combined"              0 "$SAK" -s 0 -n my_inv_pex -w "$W" "$D/$CELL.gds"
check "ihp: -s 0 -n has no wrapper"        0 bash -c "! grep -qi '^\.subckt' '$NL'"
# ext2spice writes a cell name that does not start with a letter with an "x" in front
check "ihp: -s 0 -n with a leading digit"  0 "$SAK" -s 0 -n 2inv -w "$W" "$D/$CELL.gds"
check "ihp: -s 0 -n 2inv has no wrapper"   0 bash -c "grep -q '^X0 ' '$NL' && ! grep -qi '^\.\(subckt\|ends\)' '$NL'"

# input variants
check "ihp: MAG input"                     0 "$SAK" -w "$W" "$D/$CELL.mag"
check "ihp: MAG.GZ input"                  0 "$SAK" -w "$W/gz" "$W/gz/$CELL.mag.gz"
check "ihp: mag.gz temp dir cleaned"       0 bash -c "! ls -d '$W/gz'/.pextmp_* 2>/dev/null"
check "ihp: GDS.GZ input"                  0 "$SAK" -w "$W/gz" "$W/gz/$CELL.gds.gz"
check "ihp: gds.gz temp file cleaned"      0 bash -c "[ ! -f '$W/gz/$CELL.pextmp.gds' ]"
check "ihp: -w creates multi-level dir"    0 "$SAK" -w "$W/deep/a/b" "$D/$CELL.gds"
check "ihp: nested netlist written"        0 bash -c "[ -f '$W/deep/a/b/$CELL.pex.spice' ]"
check "ihp: -d debug run"                  0 "$SAK" -d -w "$W" "$D/$CELL.gds"

# Magic's intermediate files go into a folder of the run, and the files of other cells in the result dir stay
mkdir -p "$W/others/folder.ext"
touch "$W/others/"{other.ext,other.res.ext,other.nodes,other.sim,folder.ext/data}
(cd "$W/others" && find . | sort) > "$W/others.before"
# the signal comes as soon as the folder of the run is there
check "ihp: Ctrl-C beside other files"     0 python3 - "$W/others" "$SAK" -m 3 -w "$W/others" "$D/$CELL.gds" << 'EOF'
import glob
import signal
import subprocess
import sys
import time

# a background job of a shell script ignores SIGINT
signal.signal(signal.SIGINT, signal.SIG_DFL)
run = subprocess.Popen(sys.argv[2:])
while run.poll() is None and not glob.glob(f"{sys.argv[1]}/.pextmp_*"):
    time.sleep(0.01)
run.send_signal(signal.SIGINT)
sys.exit(run.wait() != -signal.SIGINT)
EOF
check "ihp: -m 2 beside other .ext files"  0 "$SAK" -m 2 -w "$W/others" "$D/$CELL.gds"
check "ihp: -m 3 beside other .ext files"  0 "$SAK" -m 3 -w "$W/others" "$D/$CELL.gds"
check "ihp: failed run beside other files" 1 "$SAK" -m 3 -w "$W/others" "$D/${CELL}_wrongtop.gds"
check "ihp: other files stay, no leftovers" 0 bash -c "cd '$W/others' && rm '$CELL.pex.spice' '$CELL.pex.log' '${CELL}_wrongtop.pex.log' && find . | sort | cmp - '$W/others.before'"

# positional auto-derive (the cellname is resolved against the current dir only)
mkdir -p "$W/auto"
cp "$D/$CELL.gds" "$W/auto/$CELL.gds"
check "ihp: auto-derive in current dir"    0 bash -c "cd '$W/auto'  && '$SAK' '$CELL'"

# KLayout-drawn layouts use the <cell>.klay.gds naming convention, the .klay marker is
# stripped for the cell name. The stored sg13g2_inv_1.klay.gds was saved by KLayout with
# library context, so it carries an extra $$$CONTEXT_INFO$$$ top cell that the GDS top
# cell guard must tolerate.
W4=$WORKDIR/ihp_klay
mkdir -p "$W4" "$W4/auto"
check "ihp: PEX on .klay.gds"              0 "$SAK" -w "$W4" "$D/$CELL.klay.gds"
check "ihp: netlist uses stripped name"    0 bash -c "grep -qi '^\.subckt $CELL ' '$W4/$CELL.pex.spice'"
cp "$D/$CELL.klay.gds" "$W4/auto/$CELL.klay.gds"
check "ihp: auto-derive finds .klay.gds"   0 bash -c "cd '$W4/auto' && '$SAK' '$CELL'"

# guard checks (invalid input combinations a designer should not use)
check "guard: no arguments"                3 "$SAK"
check "guard: flags but no cellname"       3 "$SAK" -m 1 -w "$W"
check "guard: nonexistent cellname"        2 "$SAK" -w "$W" does_not_exist_42
check "guard: -m 0 out of range"           4 "$SAK" -m 0 -w "$W" "$D/$CELL.gds"
check "guard: -m 4 out of range"           4 "$SAK" -m 4 -w "$W" "$D/$CELL.gds"
check "guard: -m not an integer"           4 "$SAK" -m abc -w "$W" "$D/$CELL.gds"
check "guard: -s 2 out of range"           4 "$SAK" -s 2 -w "$W" "$D/$CELL.gds"
check "guard: -t not an integer"           4 "$SAK" -t abc -w "$W" "$D/$CELL.gds"
check "guard: -y negative"                 4 "$SAK" -y -1 -w "$W" "$D/$CELL.gds"
check "guard: -c not a number"             4 "$SAK" -c abc -w "$W" "$D/$CELL.gds"
check "guard: -c negative"                 4 "$SAK" -c -1 -w "$W" "$D/$CELL.gds"
check "guard: -c two decimal points"       4 "$SAK" -c 0.0.1 -w "$W" "$D/$CELL.gds"
check "guard: -c decimal point only"       4 "$SAK" -c . -w "$W" "$D/$CELL.gds"
check "guard: -c empty"                    4 "$SAK" -c "" -w "$W" "$D/$CELL.gds"
check "guard: unknown layout file format"  7 "$SAK" -w "$W" "$W/bad.xyz"
check "guard: GDS top cell mismatch"       1 "$SAK" -w "$W" "$D/${CELL}_wrongtop.gds"
check "guard: PDK_ROOT not set"            8 env PDK_ROOT= "$SAK" -w "$W" "$D/$CELL.gds"
check "guard: PDK not set"                 8 env PDK= "$SAK" -w "$W" "$D/$CELL.gds"
check "guard: PDKPATH not set"             8 env PDKPATH= "$SAK" -w "$W" "$D/$CELL.gds"
check "guard: unsupported PDK"             6 env PDK=nonexistent_pdk "$SAK" -w "$W" "$D/$CELL.gds"
check "guard: magic not in PATH"           5 env PATH=/usr/bin:/bin "$SAK" -w "$W" "$D/$CELL.gds"

# long options: parse_options must turn every one into its letter with the same value, which the debug output shows. Without PDK the runs stop after the flags.
SHORT=$(env PDK= "$SAK" -d -k -m 3 -s 0 -n my_pex -S x.cdl -R none -g "" -u -w "$W" x 2>&1); RC_SHORT=$?
LONG=$(env PDK= "$SAK" --debug -k --mode 3 --subcircuit 0 --name my_pex --schematic x.cdl --reduce none --substrate-net "" --keep-unmapped --workdir "$W" x 2>&1); RC_LONG=$?
LONG_EQ=$(env PDK= "$SAK" --debug -k --mode=3 --subcircuit=0 --name=my_pex --schematic=x.cdl --reduce=none --substrate-net="" --keep-unmapped --workdir="$W" x 2>&1); RC_EQ=$?
check "long options: same flags as the letters" 0 [ "$RC_SHORT/$SHORT" = "8/$LONG" ]
check "long options: --name=value form"         0 [ "$RC_LONG/$LONG" = "$RC_EQ/$LONG_EQ" ]
SHORT=$(env PDK= "$SAK" -d -c 0.1 -t 5000 -r 500 -y 2 x 2>&1)
LONG=$(env PDK= "$SAK" --debug --cap-threshold 0.1 --res-threshold=5000 --min-res 500 --min-delay=2 x 2>&1)
check "long options: Magic thresholds"          0 [ "$SHORT" = "$LONG" ]
check "long options: mixed PEX run"             0 "$SAK" --mode 1 --name=long_pex -w "$W/long" "$D/$CELL.gds"
check "long options: subcircuit renamed"        0 grep -qi '^\.subckt long_pex ' "$W/long/$CELL.pex.spice"
check "long options: --engine kpex runs kpex"   5 env PATH=/usr/bin:/bin "$SAK" --engine kpex -w "$W/long" "$D/$CELL.gds"
check "long options: --engine kpex takes -R"    5 env PATH=/usr/bin:/bin "$SAK" --engine=kpex -R none -w "$W/long" "$D/$CELL.gds"
check "long options: last engine wins"          0 "$SAK" -k --engine magic --cap-threshold 0.1 -w "$W/long" "$D/$CELL.gds"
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
check "guard: unknown letter"              3 "$SAK" -x -w "$W" "$D/$CELL.gds"
check "guard: unknown letter is named"     0 bash -c "'$SAK' -x -w '$W' '$D/$CELL.gds' 2>&1 | grep -q -F 'Unknown option -x'"
check "guard: letter without its value"    0 bash -c "out=\$('$SAK' -w 2>&1); [ \$? -eq 3 ] && printf '%s' \"\$out\" | grep -q -F 'Option -w needs a value'"
check "guard: letter behind the cell"      3 "$SAK" -w "$W" "$D/$CELL.gds" -k
check "guard: letter behind it is named"   0 bash -c "'$SAK' -w '$W' '$D/$CELL.gds' -k 2>&1 | grep -q -F 'Option -k must be placed before the cell name'"

# ============================================================================
# ihp-sg13cmos5l
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13cmos5l > /dev/null 2>&1

D=$DIR/ihp-sg13cmos5l
CELL=sg13cmos5l_inv_1
W=$WORKDIR/cmos5l
mkdir -p "$W"

check "cmos5l: default (C-coupled) GDS"    0 "$SAK" -w "$W" "$D/$CELL.gds"
check "cmos5l: netlist has .subckt"        0 bash -c "grep -qi '^\.subckt $CELL ' '$W/$CELL.pex.spice'"
check "cmos5l: -m 3 full-RC"               0 "$SAK" -m 3 -w "$W" "$D/$CELL.gds"

# cap_cmomf: the cell with the "device" property stays a subcircuit in every mode (see test 023), and -s 0 drops only the wrapper of the PEX cell.
for m in 1 2; do
    check "cmos5l: -m $m MoM capacitor momh.mag"   0 "$SAK" -m $m -w "$W/mom/m$m" "$D/momh.mag"
    check "cmos5l: -m $m keeps the cap_cmomf"      0 grep -q '^X0 .* cap_cmomf ' "$W/mom/m$m/momh.pex.spice"
    check "cmos5l: -m $m cap cell has c1 c2 only"  0 grep -q '^\.subckt cap_cmomf_UHRM2R c1 c2$' "$W/mom/m$m/momh.pex.spice"
done
# Magic before 8.3.720 crashed in the resistance extraction of a cell with a "device" property (RTimothyEdwards/magic#612), and with the crash avoided the kept
# capacitor of invmom.mag split the substrate net of the inverter. So a pass needs the capacitor instance in both netlists, in invmom.mag between the inverter
# output and MINUS, both transistors with bulk on source or drain and the two bulks apart, drain on the output, one gate net apart from the output, MINUS and
# the bulks, and no negative capacitor or resistor. The capacitor cell keeps only c1 and c2, the substrate port Magic gives it reaches no element.
echo "==== TEST: cmos5l: -m 3 MoM capacitor momh.mag and invmom.mag" >> "$LOG"
"$SAK" -m 3 -w "$W/mom/m3" "$D/momh.mag" > "$W/mom/m3.out" 2>&1
rc=$?
"$SAK" -m 3 -w "$W/mom/m3inv" "$D/invmom.mag" > "$W/mom/m3inv.out" 2>&1
rcinv=$?
cat "$W/mom/m3.out" "$W/mom/m3inv.out" >> "$LOG"
NLINV=$W/mom/m3inv/invmom.pex.spice
if [ "$rc" -eq 0 ] && [ "$rcinv" -eq 0 ] && grep -q '^X0 .* cap_cmomf ' "$W/mom/m3/momh.pex.spice" && grep -q '^X0 .* cap_cmomf ' "$NLINV" && \
        grep -q '^\.subckt cap_cmomf_UHRM2R c1 c2$' "$W/mom/m3/momh.pex.spice" && grep -q '^\.subckt cap_cmomf_UHRM2R c1 c2$' "$NLINV" && \
        awk '$NF == "cap_cmomf_UHRM2R" { n++; if ($2 != "PLUS" || $3 != "MINUS") bad = 1 } END { exit (n == 1 && !bad) ? 0 : 1 }' "$W/mom/m3/momh.pex.spice" && \
        awk '$NF == "cap_cmomf_UHRM2R" { nc++; c1 = $2; c2 = $3; if (NF != 4) bad = 1 }
             $6 ~ /^sg13_lv_[np]mos$/ { t = substr($6, 9, 1); nt[t]++; g[t] = $3; b[t] = $5
                 if ($2 == $5) d[t] = $4; else if ($4 == $5) d[t] = $2; else bad = 1 }
             $1 ~ /^[CcRr]/ && $4 ~ /^-/ { bad = 1 }
             END { y = "^xinv[.]Y([.]|$)"
                   exit (!bad && nc == 1 && nt["n"] == 1 && nt["p"] == 1 && c2 == "MINUS" && b["n"] != b["p"] && c1 ~ y && d["n"] ~ y && d["p"] ~ y &&
                         g["n"] == g["p"] && g["n"] != b["n"] && g["n"] != b["p"] && g["n"] !~ y && g["n"] != c2) ? 0 : 1 }' "$NLINV"; then
    PASS=$((PASS+1))
    report "[PASS] cmos5l: -m 3 MoM capacitor" 0
else
    FAIL=$((FAIL+1))
    report "[FAIL] cmos5l: -m 3 MoM capacitor (exit $rc and $rcinv, expected 0 with the cap_cmomf kept with c1 and c2 only and connected, the inverter intact and no negative capacitor or resistor)" 1
fi
# a Magic that dies by a signal in -m 3 (an out-of-memory kill, say) leaves no netlist, also none of an earlier run
mkdir -p "$W/killbin" "$W/kill"
printf '#!/bin/sh\nkill -KILL $$\n' > "$W/killbin/magic"
chmod +x "$W/killbin/magic"
echo "* netlist of an earlier run" > "$W/kill/$CELL.pex.spice"
check "cmos5l: -m 3 killed Magic leaves no netlist" 0 bash -c "PATH='$W/killbin':\$PATH '$SAK' -m 3 -w '$W/kill' '$D/$CELL.gds' > '$W/kill.out' 2>&1; [ \$? -eq 1 ] && grep -q 'No PEX netlist produced' '$W/kill.out' && [ ! -f '$W/kill/$CELL.pex.spice' ]"
# the capacitor cell itself as the top cell is flattened as before
check "cmos5l: capacitor cell as the top cell" 0 "$SAK" -w "$W/mom/top" "$D/cap_cmomf_UHRM2R.mag"
check "cmos5l: top cell gives its coupling"    0 grep -q '^C0 c1 c2 ' "$W/mom/top/cap_cmomf_UHRM2R.pex.spice"
check "cmos5l: -s 0 MoM capacitor mom.mag"      0 "$SAK" -s 0 -w "$W/mom" "$D/mom.mag"
check "cmos5l: -s 0 keeps the capacitor cell"   0 bash -c "grep -q '^X0 .* cap_cmomf ' '$W/mom/mom.pex.spice' && grep -qi '^\.subckt cap_cmomf_' '$W/mom/mom.pex.spice' && ! grep -qi '^\.subckt mom ' '$W/mom/mom.pex.spice' && [ \$(grep -ci '^\.ends' '$W/mom/mom.pex.spice') -eq 1 ]"
# the KLayout PCell of test 023 (momkl.gds), which Magic 8.3.720 extracts through SG13_dev::cap_cmomi_extract, stays a subcircuit in every mode as well
for m in 1 2 3; do
    check "cmos5l: -m $m KLayout PCell momkl.gds"   0 "$SAK" -m $m -w "$W/mom/kl$m" "$D/momkl.gds"
    check "cmos5l: -m $m keeps the cap_cmomi"       0 bash -c "grep -q '^X0 c1 c2 cap_cmomi ' '$W/mom/kl$m/momkl.pex.spice' && grep -q '^\.subckt cap_cmomi[\$]0 c1 c2\$' '$W/mom/kl$m/momkl.pex.spice' && awk '\$NF == \"cap_cmomi\$0\" { n++; if (\$2 != \"PLUS\" || \$3 != \"MINUS\") bad = 1 } END { exit (n == 1 && !bad) ? 0 : 1 }' '$W/mom/kl$m/momkl.pex.spice'"
done

# ============================================================================
# gf180mcuD
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh gf180mcuD > /dev/null 2>&1

D=$DIR/gf180mcuD
CELL=gf180mcu_fd_sc_mcu7t5v0__inv_1
W=$WORKDIR/gf180
mkdir -p "$W"

check "gf180: default (C-coupled) GDS"     0 "$SAK" -w "$W" "$D/$CELL.gds"
check "gf180: netlist has .subckt"         0 bash -c "grep -qi '^\.subckt $CELL ' '$W/$CELL.pex.spice'"

# npn_05p00x05p00 is a library cell with the property "device primitive" that labels its four pins twelve times. The flat mode extracts it from its layers, a kept cell would give a call of the four-pin model with twelve pins.
check "gf180: npn library cell npnt.mag"   0 "$SAK" -w "$W/npn" "$D/npnt.mag"
check "gf180: npn stays a four-pin call"   0 bash -c "grep -q '^X0 C B E S npn_05p00x05p00\$' '$W/npn/npnt.pex.spice' && [ \$(grep -c 'npn_05p00x05p00' '$W/npn/npnt.pex.spice') -eq 1 ]"

# ============================================================================
# sky130A
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1

D=$DIR/sky130A
CELL=sky130_fd_sc_hd__inv_1
W=$WORKDIR/sky130
mkdir -p "$W"

check "sky130: default (C-coupled) GDS"    0 "$SAK" -w "$W" "$D/$CELL.gds"
check "sky130: netlist has .subckt"        0 bash -c "grep -qi '^\.subckt $CELL ' '$W/$CELL.pex.spice'"
check "sky130: -m 3 full-RC"               0 "$SAK" -m 3 -w "$W" "$D/$CELL.gds"

# ============================================================================
# kpex 2.5D engine (-k): ihp-sg13g2 matrix incl. the guard checks
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1

D=$DIR/ihp-sg13g2
CELL=sg13g2_inv_1
W=$WORKDIR/kpex_ihp
mkdir -p "$W" "$W/gz" "$W/auto"
NL=$W/$CELL.pex.spice
gzip -c "$D/$CELL.gds" > "$W/gz/$CELL.gds.gz"
# the auto-derive lookup of the Magic engine finds the .mag first, kpex must take the GDS
cp "$D/$CELL.gds" "$D/$CELL.mag" "$W/auto/"

# kpex's PEX-LVS puts the substrate on one global net (sub! in the IHP PDKs), a port of the
# netlist unless a tap and a label name it otherwise. The inverter has its taps under VSS, so a
# Metal1 cell made here gives the sub! port: its wires sort before sub! and VSS, so that the
# port list wraps onto "+" lines with both on them, and each wire couples to VSS and sub!.
SUBTIE=$W/subtie.gds
python3 - "$SUBTIE" > /dev/null 2>&1 << 'EOF'
import sys
import klayout.db as db
ly = db.Layout()
ly.dbu = 0.001
top = ly.create_cell("subtie")
m1, m1_pin, m1_text = ly.layer(8, 0), ly.layer(8, 2), ly.layer(8, 25)
names = [f"a_long_wire_name_{i}" for i in range(1, 9)] + ["VSS"]
for i, name in enumerate(names):
    box = db.Box(0, i * 1000, 20000, i * 1000 + 300)
    top.shapes(m1).insert(box)
    top.shapes(m1_pin).insert(box)
    top.shapes(m1_text).insert(db.Text(name, db.Trans(db.Point(100, i * 1000 + 150))))
ly.write(sys.argv[1])
EOF
# a schematic with the wrong NMOS width, which the full-RC check of kpex must reject
cat > "$W/wrong_w.cdl" << EOF
.SUBCKT $CELL A VDD VSS Y
MN0 Y A VSS VSS sg13_lv_nmos w=1u l=0.13u
MP0 Y A VDD VDD sg13_lv_pmos w=1.12u l=0.13u
.ENDS
EOF
CDL=$PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/cdl/sg13g2_stdcell.cdl

# default C-coupled extraction plus netlist and cleanup checks
check "kpex ihp: default (C-coupled) GDS"     0 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "kpex ihp: netlist starts with header"  0 bash -c "head -1 '$NL' | grep -q '^\* PEX produced on .* with m=2 and s=1 (kpex 2.5D: --mode CC --blackbox y)$'"
check "kpex ihp: netlist has .subckt $CELL"   0 bash -c "grep -qi '^\.subckt $CELL ' '$NL' && grep -qi '^\.ends $CELL$' '$NL'"
check "kpex ihp: netlist contains devices"    0 bash -c "grep -q 'created by KPEX' '$NL' && grep -q '^X.* sg13_lv_nmos ' '$NL' && grep -q '^X.* sg13_lv_pmos ' '$NL' && grep -q '^C' '$NL'"
check "kpex ihp: kpex log written"            0 bash -c "grep -q 'kpex extract' '$W/$CELL.pex.log'"
check "kpex ihp: no run dir leftover"         0 bash -c "! ls -d '$W'/.pextmp_kpex_* 2>/dev/null"
check "kpex ihp: no .tmp netlist leftover"    0 bash -c "[ ! -f '$NL.tmp' ]"

# PEX modes and reduction
check "kpex ihp: -m 1 (kpex --mode C)"        0 "$SAK" -k -m 1 -w "$W" "$D/$CELL.gds"
check "kpex ihp: -m 1 header notes --mode C"  0 bash -c "head -1 '$NL' | grep -q 'with m=1 and s=1 (kpex 2.5D: --mode C --blackbox y)'"
check "kpex ihp: -m 3 (kpex --mode RC)"       0 "$SAK" -k -m 3 -w "$W" "$D/$CELL.gds"
check "kpex ihp: -m 3 reduces with TICER"     0 bash -c "head -1 '$NL' | grep -q -- '--mode RC --reduce ticer --blackbox y' && grep -q '^R' '$NL'"
check "kpex ihp: -m 3 -R none"                0 "$SAK" -k -m 3 -R none -w "$W" "$D/$CELL.gds"
check "kpex ihp: -R none in header"           0 bash -c "head -1 '$NL' | grep -q -- '--reduce none'"
check "kpex ihp: -m 3 -R floating"            0 "$SAK" -k -m 3 -R floating -w "$W" "$D/$CELL.gds"

# subcircuit handling
check "kpex ihp: -n renames the subcircuit"   0 "$SAK" -k -n my_inv_pex -w "$W" "$D/$CELL.gds"
check "kpex ihp: .subckt/.ends my_inv_pex"    0 bash -c "grep -qi '^\.subckt my_inv_pex ' '$NL' && grep -qi '^\.ends my_inv_pex$' '$NL'"
check "kpex ihp: -s 0 run"                    0 "$SAK" -k -s 0 -w "$W" "$D/$CELL.gds"
check "kpex ihp: -s 0 strips .subckt/.ends"   0 bash -c "grep -q 'created by KPEX' '$NL' && ! grep -qiE '^\.(subckt|ends)' '$NL'"
check "kpex ihp: -s 0 keeps devices and caps" 0 bash -c "grep -q 'created by KPEX' '$NL' && grep -q '^X' '$NL' && grep -q '^C' '$NL'"

# schematic (-S): the full-RC check passes against the stdcell CDL and fails against a wrong one
check "kpex ihp: -m 3 -S stdcell CDL"         0 "$SAK" -k -m 3 -S "$CDL" -w "$W" "$D/$CELL.gds"
check "kpex ihp: -m 3 -S wrong schematic"     1 "$SAK" -k -m 3 -S "$W/wrong_w.cdl" -w "$W" "$D/$CELL.gds"
check "kpex ihp: failed run leaves no netlist" 0 bash -c "[ ! -f '$NL' ] && [ ! -f '$NL.tmp' ]"
check "kpex ihp: failed run keeps run dir"    0 bash -c "ls -d '$W'/.pextmp_kpex_${CELL}_* > /dev/null 2>&1"
rm -rf "$W"/.pextmp_kpex_*
check "kpex ihp: -m 2 wrong schematic warns"  0 bash -c "'$SAK' -k -m 2 -S '$W/wrong_w.cdl' -w '$W' '$D/$CELL.gds' | grep -q '^\[WARNING\] kpex found the extracted netlist inconsistent'"
check "kpex ihp: -m 2 CDL does not warn"      0 bash -c "'$SAK' -k -m 2 -S '$CDL' -w '$W' '$D/$CELL.gds' > '$W/cdl.out' && ! grep -q '^\[WARNING\] kpex found' '$W/cdl.out'"
check "kpex ihp: -d -m 3 -S wrong schematic"  1 "$SAK" -d -k -m 3 -S "$W/wrong_w.cdl" -w "$W" "$D/$CELL.gds"
rm -rf "$W"/.pextmp_kpex_*
check "kpex ihp: -d debug run"                0 "$SAK" -d -k -w "$W" "$D/$CELL.gds"
check "kpex ihp: -d run leaves no run dir"    0 bash -c "head -1 '$NL' | grep -q 'kpex 2.5D' && ! ls -d '$W'/.pextmp_kpex_* 2>/dev/null"

# substrate tie (-g)
SNL=$W/subtie.pex.spice
check "kpex ihp: subtie test cell made"       0 bash -c "[ -s '$SUBTIE' ]"

# the Magic engine wraps the port list of subtie onto "+" lines too, and -s 0 has to drop them with the .subckt line
check "ihp: Magic wraps the subtie port list"  0 bash -c "'$SAK' -w '$W/magic_s1' '$SUBTIE' && grep -q '^+' '$W/magic_s1/subtie.pex.spice'"
check "ihp: -s 0 on a port list with + lines" 0 "$SAK" -s 0 -w "$W/magic_s0" "$SUBTIE"
check "ihp: -s 0 drops the + lines too"       0 bash -c "grep -q '^C0 ' '$W/magic_s0/subtie.pex.spice' && ! grep -qiE '^(\+|\.subckt|\.ends)' '$W/magic_s0/subtie.pex.spice'"

check "kpex ihp: subtie -m 3 -n (tie to VSS)" 0 "$SAK" -k -m 3 -n subtie_pex -w "$W" "$SUBTIE"
check "kpex ihp: tied port list on one line"  0 bash -c "grep -q '^\.SUBCKT subtie_pex .*a_long_wire_name_8 .*VSS' '$SNL' && ! grep -q '^+' '$SNL'"
check "kpex ihp: no sub! left"                0 bash -c "grep -q 'created by KPEX' '$SNL' && ! grep -v '^\*' '$SNL' | grep -q 'sub!'"
check "kpex ihp: no R/C from VSS to VSS"      0 bash -c "grep -q 'created by KPEX' '$SNL' && ! awk '/^[RrCc]/ && \$2 == \$3' '$SNL' | grep -q ."
check "kpex ihp: wires couple to VSS"         0 bash -c "[ \$(grep -c '^C.* VSS ' '$SNL') -ge 8 ]"
check "kpex ihp: header notes the tie"        0 bash -c "head -1 '$SNL' | grep -q 'substrate port sub! tied to VSS)$'"
check "kpex ihp: subtie -s 0 with tie"        0 "$SAK" -k -s 0 -w "$W" "$SUBTIE"
check "kpex ihp: -s 0 tie drops wrapped list" 0 bash -c "! grep -qiE '^(\.subckt|\.ends|\+)' '$SNL' && ! grep -v '^\*' '$SNL' | grep -q 'sub!'"
check "kpex ihp: subtie -g '' keeps sub!"     0 "$SAK" -k -g "" -w "$W" "$SUBTIE"
check "kpex ihp: sub! port kept"              0 bash -c "grep -A2 '^\.SUBCKT subtie ' '$SNL' | grep -q 'sub!'"
check "kpex ihp: subtie -g a_long_wire_name_1" 0 "$SAK" -k -g a_long_wire_name_1 -w "$W" "$SUBTIE"
check "kpex ihp: tie to another port net"     0 bash -c "head -1 '$SNL' | grep -q 'sub! tied to a_long_wire_name_1)$' && ! grep -v '^\*' '$SNL' | grep -q 'sub!'"

# input variants
check "kpex ihp: GDS.GZ input"                0 "$SAK" -k -w "$W/gz" "$W/gz/$CELL.gds.gz"
check "kpex ihp: gds.gz netlist written"      0 bash -c "grep -q 'created by KPEX' '$W/gz/$CELL.pex.spice' && grep -qi '^\.subckt $CELL ' '$W/gz/$CELL.pex.spice'"
check "kpex ihp: PEX on .klay.gds"            0 "$SAK" -k -w "$W" "$D/$CELL.klay.gds"
check "kpex ihp: netlist uses stripped name"  0 bash -c "grep -q 'created by KPEX' '$NL' && grep -qi '^\.subckt $CELL ' '$NL'"
check "kpex ihp: auto-derive takes the GDS"   0 bash -c "cd '$W/auto' && '$SAK' -k '$CELL' && grep -q 'created by KPEX' '$CELL.pex.spice' && grep -qi '^\.subckt $CELL ' '$CELL.pex.spice'"
check "kpex ihp: -w creates multi-level dir"  0 "$SAK" -k -w "$W/deep/a/b" "$D/$CELL.gds"
check "kpex ihp: nested netlist written"      0 bash -c "grep -q 'created by KPEX' '$W/deep/a/b/$CELL.pex.spice'"

# guard checks
check "kpex guard: MAG input"                 7 "$SAK" -k -w "$W" "$D/$CELL.mag"
check "kpex guard: -t with -k"                4 "$SAK" -k -t 5000 -w "$W" "$D/$CELL.gds"
check "kpex guard: -c with -k"                4 "$SAK" -k -c 0.1 -w "$W" "$D/$CELL.gds"
check "kpex guard: -S without -k"             4 "$SAK" -S "$CDL" -w "$W" "$D/$CELL.gds"
check "kpex guard: -g without -k"             4 "$SAK" -g VSS -w "$W" "$D/$CELL.gds"
check "kpex guard: -u without -k"             4 "$SAK" -u -w "$W" "$D/$CELL.gds"
check "kpex guard: -R unknown reduction"      4 "$SAK" -k -m 3 -R fast -w "$W" "$D/$CELL.gds"
check "kpex guard: -S file not found"         2 "$SAK" -k -S "$W/does_not_exist.cdl" -w "$W" "$D/$CELL.gds"
check "kpex guard: -g net is no port"         1 "$SAK" -k -g no_such_net -w "$W" "$SUBTIE"
check "kpex guard: kpex netlist kept after it" 0 bash -c "grep -q 'created by KPEX' '$W/subtie.pex.spice.tmp' && [ ! -f '$W/subtie.pex.spice' ]"
check "kpex guard: -g names the substrate"    4 "$SAK" -k -g 'sub!' -w "$W" "$SUBTIE"
check "kpex guard: GDS has no such cell"      1 "$SAK" -k -w "$W" "$D/${CELL}_wrongtop.gds"
check "kpex guard: PDK unknown to kpex"       6 env PDK=sky130B "$SAK" -k -w "$W" "$D/$CELL.gds"
check "kpex guard: kpex not in PATH"          5 env PATH=/usr/bin:/bin "$SAK" -k -w "$W" "$D/$CELL.gds"
rm -rf "$W"/.pextmp_kpex_*

# ============================================================================
# kpex 2.5D engine (-k): ihp-sg13cmos5l, gf180mcuD, sky130A
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13cmos5l > /dev/null 2>&1
D=$DIR/ihp-sg13cmos5l
CELL=sg13cmos5l_inv_1
W=$WORKDIR/kpex_cmos5l
mkdir -p "$W"
check "kpex cmos5l: default (C-coupled) GDS"  0 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "kpex cmos5l: netlist has .subckt"      0 bash -c "grep -q 'created by KPEX' '$W/$CELL.pex.spice' && grep -qi '^\.subckt $CELL ' '$W/$CELL.pex.spice'"
check "kpex cmos5l: -m 3 full-RC"             0 "$SAK" -k -m 3 -w "$W" "$D/$CELL.gds"
check "kpex cmos5l: subtie (tie to VSS)"      0 "$SAK" -k -w "$W" "$SUBTIE"
check "kpex cmos5l: sub! tied to VSS"         0 bash -c "grep -q 'created by KPEX' '$W/subtie.pex.spice' && head -1 '$W/subtie.pex.spice' | grep -q 'substrate port sub! tied to VSS)$' && ! grep -v '^\*' '$W/subtie.pex.spice' | grep -q 'sub!'"

# the gf180mcuD inverter has no tap, so its substrate is the port SUB
# shellcheck source=/dev/null
source sak-pdk-script.sh gf180mcuD > /dev/null 2>&1
D=$DIR/gf180mcuD
CELL=gf180mcu_fd_sc_mcu7t5v0__inv_1
W=$WORKDIR/kpex_gf180
mkdir -p "$W"
check "kpex gf180: default (C-coupled) GDS"   0 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "kpex gf180: SUB tied to VSS"           0 bash -c "grep -q 'created by KPEX' '$W/$CELL.pex.spice' && grep -qi '^\.subckt $CELL .*VSS' '$W/$CELL.pex.spice' && ! grep -v '^\*' '$W/$CELL.pex.spice' | grep -qw 'SUB'"
check "kpex gf180: -m 3 full-RC"              0 "$SAK" -k -m 3 -w "$W" "$D/$CELL.gds"
check "kpex gf180: full-RC netlist written"   0 bash -c "grep -q 'created by KPEX' '$W/$CELL.pex.spice' && head -1 '$W/$CELL.pex.spice' | grep -q -- '--mode RC --reduce ticer'"

# The top-level well labels name the bulk ports, so -g must leave them separate from the supply rails.
# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1
D=$DIR/sky130A
CELL=sky130_fd_sc_hd__inv_1
W=$WORKDIR/kpex_sky130
mkdir -p "$W"
check "kpex sky130: default (C-coupled) GDS"  0 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "kpex sky130: inverter ports"            0 grep -q "^\.SUBCKT $CELL A VGND VNB VPB VPWR Y$" "$W/$CELL.pex.spice"
check "kpex sky130: NMOS bulk on VNB"         0 grep -q '^X.* VNB sky130_fd_pr__nfet_' "$W/$CELL.pex.spice"
check "kpex sky130: PMOS bulk on VPB"         0 grep -q '^X.* VPB sky130_fd_pr__pfet_' "$W/$CELL.pex.spice"
check "kpex sky130: -m 3 -g VGND"             0 "$SAK" -k -m 3 -g VGND -w "$W" "$D/$CELL.gds"
check "kpex sky130: -g VGND keeps VNB"        0 grep -q "^\.SUBCKT $CELL A VGND VNB VPB VPWR Y$" "$W/$CELL.pex.spice"
check "kpex sky130: inverter without -u"      0 bash -c "'$SAK' -k -w '$W' '$D/$CELL.gds' > /dev/null && tail -n +2 '$W/$CELL.pex.spice' > '$W/no_u_body.spice'"
check "kpex sky130: -u on the inverter, no warning" 0 bash -c "'$SAK' -k -u -w '$W' '$D/$CELL.gds' > '$W/u.out' && ! grep -q '^\[WARNING\] kpex kept' '$W/u.out'"
check "kpex sky130: -u leaves mapped devices" 0 bash -c "head -1 '$W/$CELL.pex.spice' | grep -q -- '--blackbox y --unmapped-devices keep)$' && tail -n +2 '$W/$CELL.pex.spice' | grep -v '^\*' | cmp -s - <(grep -v '^\*' '$W/no_u_body.spice')"

# the photodiode has no model in the PDK: kpex extracts sky130_fd_pr__photodiode and stops, unless -u keeps it
PD=sky130_photodiode
check "kpex sky130: photodiode stops without -u" 1 "$SAK" -k -w "$W" "$D/$PD.gds"
check "kpex sky130: the stop points at -u"    0 bash -c "'$SAK' -k -w '$W' '$D/$PD.gds' > '$W/pd.out'; grep -q '^\[ERROR\] kpex has no model for a device of the layout, -u keeps it' '$W/pd.out'"
rm -rf "$W"/.pextmp_kpex_*
check "kpex sky130: photodiode -u warns"      0 bash -c "'$SAK' -k -u -w '$W' '$D/$PD.gds' > '$W/pd_u.out' && grep -q '^\[WARNING\] kpex kept a device it has no model for' '$W/pd_u.out'"
check "kpex sky130: -u keeps the photodiode"  0 bash -c "grep -q '^D.* A C .*sky130_fd_pr__photodiode' '$W/$PD.pex.spice' && grep -q '^\* Unmapped LVS device: sky130_fd_pr__photodiode' '$W/$PD.pex.spice' && head -1 '$W/$PD.pex.spice' | grep -q -- '--mode CC --blackbox y --unmapped-devices keep)$'"
check "kpex sky130: photodiode -u -m 1"       0 "$SAK" -k -u -m 1 -w "$W" "$D/$PD.gds"
check "kpex sky130: -u -m 1 keeps it"         0 bash -c "grep -q '^D.*sky130_fd_pr__photodiode' '$W/$PD.pex.spice'"
check "kpex sky130: photodiode -u -m 3"       0 "$SAK" -k -u -m 3 -w "$W" "$D/$PD.gds"
check "kpex sky130: -u -m 3 keeps it"         0 bash -c "grep -q '^D.*sky130_fd_pr__photodiode' '$W/$PD.pex.spice' && head -1 '$W/$PD.pex.spice' | grep -q -- '--mode RC --reduce ticer --blackbox y --unmapped-devices keep)$'"
# The photodiode has no well label or VSS port. Only an explicit tie removes sky130_gnd.
check "kpex sky130: no VSS, sky130_gnd kept"  0 grep -q "^\.SUBCKT $PD A C sky130_gnd$" "$W/$PD.pex.spice"
check "kpex sky130: photodiode -g A"          0 "$SAK" -k -u -m 3 -g A -w "$W" "$D/$PD.gds"
check "kpex sky130: sky130_gnd tied to A"     0 bash -c "head -1 '$W/$PD.pex.spice' | grep -q 'substrate port sky130_gnd tied to A)$' && grep -q '^\.SUBCKT $PD A C$' '$W/$PD.pex.spice' && ! grep -v '^\*' '$W/$PD.pex.spice' | grep -qw sky130_gnd"
check "kpex sky130: C now couples to A"       0 grep -Eq '^C[^ ]* (A C|C A) ' "$W/$PD.pex.spice"
check "kpex sky130: -u leaves no run dir"     0 bash -c "! ls -d '$W'/.pextmp_kpex_* 2>/dev/null"

# ============================================================================
# summary
# ============================================================================

if [ "$FAIL" -ne 0 ]; then
    echo "[ERROR] Test <sak-pex.sh regression> FAILED! $PASS passed, $FAIL failed. Check the log file $LOG for details."
    exit 1
else
    echo "[INFO] Test <sak-pex.sh regression> passed ($PASS checks)."
    exit 0
fi
