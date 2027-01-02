#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Smoke/regression test for sak-drc.sh.
#
# Runs Magic, KLayout and gdscheck DRC on a standard cell inverter in all
# supported PDKs (sky130A, gf180mcuD, ihp-sg13g2, ihp-sg13cmos5l), covers the
# input variants (.gds/.mag/.klay.gds layouts, gzipped layouts, auto-derive),
# all three -l DRC levels incl. the per-level report gating, the gdscheck
# suites, decks and waivers, and checks that invalid combinations are caught with the
# documented exit codes.
#
# Some runs are expected DIRTY (exit 1) because a standard cell in isolation
# violates chip-level or row-level rules by design (see README.md). These
# cases prove that the violation detection works. If a PDK or tool update
# changes such a verdict, this test flags it so the baseline can be reviewed.
#
# Set SAK_DRC=<path> to test a not-yet-installed version of the script.
#
# Only the verdict is printed on the console; the per-case results and the full
# command output go into the log. Set SAK_TEST_VERBOSE=1 to see every case.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/024
LOG=$WORKDIR/sak_drc_test.log
mkdir -p "$WORKDIR"
: > "$LOG"

# allow testing a not-yet-installed script version, resolve to an absolute path
SAK_DRC=${SAK_DRC:-sak-drc.sh}
SAK=$(command -v "$SAK_DRC")
if [ -z "$SAK" ]; then
    echo "[ERROR] Test <sak-drc.sh regression> FAILED! <$SAK_DRC> not found. Check the log file $LOG for details."
    exit 1
fi

PASS=0
FAIL=0

# a rule name ending in R (e.g. Pad.fR_M1, Pad.d1R) is a recommended rule. A report names every rule that ran, also one without a finding.
REC='<name>[^<]*R(_[A-Za-z0-9]+)?</name>'
# the other rule names of the given reports, one per line
others() { cat "$@" 2>/dev/null | grep -o "<name>[^<]*</name>" | grep -v -E "$REC" | sort -u; }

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

# valid Magic runs (the inverter is DRC clean in ihp-sg13g2)
check "ihp: -m GDS"                        0 "$SAK" -m -w "$W" "$D/$CELL.gds"
check "ihp: magic report written"          0 bash -c "grep -q 'COUNT: 0' '$W/$CELL.magic.drc/$CELL.magic.drc.rpt'"
check "ihp: -m MAG"                        0 "$SAK" -m -w "$W" "$D/$CELL.mag"
check "ihp: -m GDS.GZ"                     0 "$SAK" -m -w "$W/gz" "$W/gz/$CELL.gds.gz"
check "ihp: -m MAG.GZ"                     0 "$SAK" -m -w "$W/gz" "$W/gz/$CELL.mag.gz"
check "ihp: gz temp files cleaned up"      0 bash -c "! ls '$W/gz'/*.drctmp.* 2>/dev/null"
check "ihp: -w creates multi-level dir"    0 "$SAK" -m -w "$W/deep/a/b" "$D/$CELL.gds"
check "ihp: -d debug run"                  0 "$SAK" -d -m -w "$W" "$D/$CELL.gds"
check "ihp: -f matching no cell is clean"  0 "$SAK" -m -f 'via*' -w "$W" "$D/$CELL.gds"
check "ihp: -c clean rerun"                0 "$SAK" -m -c -w "$W" "$D/$CELL.gds"

# a layout with known errors, two Metal2 spacing violations (M2.b) in its top cell and two in a subcell: every engine has to fail it, so a clean verdict here means the check did not run
check "ihp: -m finds known errors"         1 "$SAK" -m -w "$W/err" "$D/drc_errors.gds"
check "ihp: magic report counts them"      0 bash -c "grep -q 'COUNT: [1-9]' '$W/err/drc_errors.magic.drc/drc_errors.magic.drc.rpt'"
# Magic lists only the markers inside the box it checks, and the errors of a subcell only once it has checked that cell: a wire too narrow that fills its cell, with the marker beside it, and a top cell that holds only an instance of drc_errors_sub
check "ihp: -m finds an error on the edge"  1 "$SAK" -m -w "$W/edge" "$D/drc_edge.gds"
check "ihp: Magic reports M1.a"             0 grep -q -F "(M1.a)" "$W/edge/drc_edge.magic.drc/drc_edge.magic.drc.rpt"
check "ihp: -k finds an error on the edge"  1 "$SAK" -k -w "$W/edge" "$D/drc_edge.gds"
check "ihp: -m finds errors of an instance" 1 "$SAK" -m -w "$W/inst" "$D/drc_errors_inst.gds"
check "ihp: Magic reports M2.b"             0 grep -q -F "(M2.b)" "$W/inst/drc_errors_inst.magic.drc/drc_errors_inst.magic.drc.rpt"
check "ihp: -k finds errors of an instance" 1 "$SAK" -k -w "$W/inst" "$D/drc_errors_inst.gds"
check "ihp: -f on the subcell finds them"  1 "$SAK" -m -f 'drc_errors_sub' -w "$W/err_f" "$D/drc_errors.gds"
check "ihp: -f flattened the subcell"      0 bash -c "grep -q 'Saving contents of cell drc_errors_sub' '$W/err_f/drc_errors.magic.drc/drc_errors.magic.drc.log'"
# the pattern reaches Magic verbatim: a [...] set must match like a glob, an escaped * must stay literal and flatten nothing
check "ihp: -f [...] set finds them"       1 "$SAK" -m -f 'drc_errors_su[ab]' -w "$W/err_set" "$D/drc_errors.gds"
check "ihp: -f [...] set flattened it"     0 bash -c "grep -q 'Saving contents of cell drc_errors_sub' '$W/err_set/drc_errors.magic.drc/drc_errors.magic.drc.log'"
check "ihp: -f escaped * finds them"       1 "$SAK" -m -f 'drc_errors\*' -w "$W/err_esc" "$D/drc_errors.gds"
# a repeated -f adds a pattern: both reach Magic, the second one flattens the subcell
check "ihp: -f twice, first flattens"      1 "$SAK" -m -f 'drc_errors_sub' -f 'via*' -w "$W/err_ff1" "$D/drc_errors.gds"
check "ihp: -f twice, first flattened it"  0 bash -c "grep -q 'Saving contents of cell drc_errors_sub' '$W/err_ff1/drc_errors.magic.drc/drc_errors.magic.drc.log'"
check "ihp: -f twice, second flattens"     1 "$SAK" -m -f 'via*' -f 'drc_errors_sub' -w "$W/err_ff2" "$D/drc_errors.gds"
check "ihp: -f twice, second flattened it" 0 bash -c "grep -q 'Saving contents of cell drc_errors_sub' '$W/err_ff2/drc_errors.magic.drc/drc_errors.magic.drc.log'"
# -p adds the patterns of the PDK's read_*_gds.tcl lists: RSC_* of the SRAM list flattens the subcell RSC_pdk_flatglob_sub, and its errors stay
check "ihp: -p layout fails without -p"    1 "$SAK" -m -w "$W/pdk_no" "$D/pdk_flatglob.gds"
check "ihp: -p finds the errors"           1 "$SAK" -m -p -w "$W/pdk" "$D/pdk_flatglob.gds"
check "ihp: -p flattened the subcell"      0 bash -c "grep -q 'Saving contents of cell RSC_pdk_flatglob_sub' '$W/pdk/pdk_flatglob.magic.drc/pdk_flatglob.magic.drc.log'"
# a listed pattern that matches the top cell is left out with a warning, so the top cell is still checked
check "ihp: -p keeps a matching top cell"  1 bash -c "'$SAK' -m -p -w '$W/pdk_top' '$D/RSC_pdk_top.gds' > '$W/pdk_top.out' 2>&1"
check "ihp: -p warns about that pattern"   0 grep -q 'matches the top cell <RSC_pdk_top> and is left out' "$W/pdk_top.out"
# an IO pad of the PDK reports false "can't abut" and "can't overlap" errors read hierarchically, none with read_io_gds.tcl
mkdir -p "$W/io"
cat > "$W/io/cut.py" << 'EOF'
import os
import klayout.db as k
ly = k.Layout()
ly.read(os.path.join(os.environ["PDKPATH"], "libs.ref/sg13g2_io/gds/sg13g2_io.gds"))
opt = k.SaveLayoutOptions()
opt.select_cell(ly.cell("sg13g2_IOPadVss").cell_index())
ly.write(os.path.join(os.environ["IO_DIR"], "sg13g2_IOPadVss.gds"), opt)
EOF
IO_DIR=$W/io klayout -b -r "$W/io/cut.py" >> "$LOG" 2>&1
check "ihp: IO pad fails without -p"       1 "$SAK" -m -w "$W/io" "$W/io/sg13g2_IOPadVss.gds"
check "ihp: IO pad is clean with -p"       0 "$SAK" -m -p -w "$W/io_p" "$W/io/sg13g2_IOPadVss.gds"
check "ihp: -k finds known errors"         1 "$SAK" -k -w "$W/err" "$D/drc_errors.gds"
check "ihp: -g finds known errors"         1 "$SAK" -g -w "$W/err" "$D/drc_errors.gds"

# valid KLayout runs (macro and precheck are clean, regular adds the
# chip-level density checks that a single standard cell fails by design)
check "ihp: -k macro (default level)"      0 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "ihp: klayout report written"        0 bash -c "ls '$W/$CELL.klayout.drc'/*.lyrdb > /dev/null 2>&1"
check "ihp: macro checks Pad.fR_M1"        0 bash -c "grep -q -F '<name>Pad.fR_M1</name>' '$W/$CELL.klayout.drc'/*.lyrdb"
# -R leaves out the recommended rules
check "ihp: -k -R macro"                   0 "$SAK" -k -R -w "$W/rec" "$D/$CELL.gds"
check "ihp: -R macro has no recommended"   0 bash -c "! find '$W/rec/$CELL.klayout.drc' -name '*.lyrdb' -exec grep -q -E '$REC' {} +"
others "$W/$CELL.klayout.drc"/*.lyrdb > "$W/rules.macro"
others "$W/rec/$CELL.klayout.drc"/*.lyrdb > "$W/rules.macro_R"
check "ihp: -R keeps the other macro rules" 0 bash -c "[ -s '$W/rules.macro' ] && diff '$W/rules.macro' '$W/rules.macro_R'"
# a pad cell that fails only recommended rules (Pad.fR_TM2 of the main deck, Pad.aR and Pad.bR of the extra rules and of Magic), so -R turns the KLayout verdict
check "ihp: -k pad fails Pad.fR"           1 "$SAK" -k -w "$W/pad" "$D/pad_recommended.gds"
check "ihp: -k -R pad is clean"            0 "$SAK" -k -R -w "$W/pad_R" "$D/pad_recommended.gds"
check "ihp: -g pad is clean"               0 "$SAK" -g -w "$W/pad" "$D/pad_recommended.gds"
check "ihp: -m -R pad keeps Pad.bR"        1 "$SAK" -m -R -w "$W/pad_R" "$D/pad_recommended.gds"
check "ihp: Magic reports Pad.bR"          0 grep -q -F "(Pad.bR)" "$W/pad_R/pad_recommended.magic.drc/pad_recommended.magic.drc.rpt"
check "ihp: -k -l precheck"                0 "$SAK" -k -l precheck -w "$W" "$D/$CELL.gds"
check "ihp: -k -l regular reports density" 1 "$SAK" -k -l regular -w "$W" "$D/$CELL.gds"
# macro leaves out the extra rules with a message, --extra-rules runs them: a Metal1 box of 0.06 um2 fails M1.d, which no other deck holds
mkdir -p "$W/extra"
python3 - "$W/extra" <<'EOF'
import sys
import klayout.db as db
layout = db.Layout()
layout.create_cell("small_area").shapes(layout.layer(8, 0)).insert(db.DBox(0, 0, 0.3, 0.2))
layout.write(f"{sys.argv[1]}/small_area.gds")
EOF
check "ihp: -k macro names --extra-rules" 0 bash -c "'$SAK' -k -w '$W/extra' '$W/extra/small_area.gds' | grep -q -F -e '--extra-rules adds'"
check "ihp: -k --extra-rules finds M1.d"  1 "$SAK" -k --extra-rules -w "$W/extra" "$W/extra/small_area.gds"
check "ihp: M1.d is in the extra rules"   0 bash -c "grep -q \"<category>'M1.d'\" '$W/extra/small_area.klayout.drc/maximal'/*.lyrdb"
check "ihp: --extra-rules on a clean cell" 0 "$SAK" -k --extra-rules -w "$W/extra" "$D/$CELL.gds"
check "ihp: -k GDS.GZ"                     0 "$SAK" -k -w "$W/gz" "$W/gz/$CELL.gds.gz"
check "ihp: -b runs both engines"          0 "$SAK" -b -w "$W" "$D/$CELL.gds"

# KLayout process limit: -j 1 runs the four regular parts (main, extra rules, density, antenna) one after another, each with its own report. Above -j 4 the rule deck is split into one process per rule table.
check "ihp: -k -l regular -j 1 density"    1 "$SAK" -k -l regular -j 1 -w "$W/j1" "$D/$CELL.gds"
check "ihp: -j 1 ran every regular part"   0 bash -c "for p in . maximal density antenna; do ls '$W/j1/$CELL.klayout.drc'/\$p/*.lyrdb > /dev/null 2>&1 || exit 1; done"
check "ihp: -j 1 main checks Pad.fR_M1"    0 bash -c "grep -q -F '<name>Pad.fR_M1</name>' '$W/j1/$CELL.klayout.drc'/*.lyrdb"
check "ihp: -j 1 extra rules check Pad.d1R" 0 bash -c "grep -q -F '<name>Pad.d1R</name>' '$W/j1/$CELL.klayout.drc/maximal'/*.lyrdb"
# -R reaches every part, the extra-rules deck included
check "ihp: -k -l regular -j 1 -R density" 1 "$SAK" -k -l regular -j 1 -R -w "$W/j1R" "$D/$CELL.gds"
check "ihp: -j 1 -R ran every regular part" 0 bash -c "for p in . maximal density antenna; do ls '$W/j1R/$CELL.klayout.drc'/\$p/*.lyrdb > /dev/null 2>&1 || exit 1; done"
check "ihp: -j 1 -R has no recommended"    0 bash -c "! find '$W/j1R/$CELL.klayout.drc' -name '*.lyrdb' -exec grep -q -E '$REC' {} +"
for p in . maximal density antenna; do
    others "$W/j1/$CELL.klayout.drc/$p"/*.lyrdb > "$W/rules.j1.${p#.}"
    others "$W/j1R/$CELL.klayout.drc/$p"/*.lyrdb > "$W/rules.j1R.${p#.}"
done
check "ihp: -j 1 -R keeps the other rules" 0 bash -c "for p in '' maximal density antenna; do [ -s '$W/rules.j1.'\$p ] && diff '$W/rules.j1.'\$p '$W/rules.j1R.'\$p || exit 1; done"
check "ihp: -k -j 8 splits the tables"     0 "$SAK" -k -j 8 -w "$W/j8" "$D/$CELL.gds"

# valid gdscheck runs (macro runs the core suite and is clean, the precheck and
# main suites include the chip-level density rules that a single cell fails)
check "ihp: -g macro (default level)"      0 "$SAK" -g -w "$W" "$D/$CELL.gds"
check "ihp: gdscheck report written"       0 bash -c "[ -f '$W/$CELL.gdscheck.drc/$CELL.lyrdb' ]"
check "ihp: -g -l precheck reports density" 1 "$SAK" -g -l precheck -w "$W" "$D/$CELL.gds"
check "ihp: -g -l regular reports density" 1 "$SAK" -g -l regular -w "$W" "$D/$CELL.gds"
check "ihp: -g -s density"                 1 "$SAK" -g -s density -w "$W" "$D/$CELL.gds"
check "ihp: -g -s antenna"                 0 "$SAK" -g -s antenna -w "$W" "$D/$CELL.gds"
check "ihp: -g -s runs the given suite"    0 bash -c "grep -q '^Suite: antenna' '$W/$CELL.gdscheck.drc/$CELL.drc.log'"
check "ihp: -g -s empty derives the suite" 0 "$SAK" -g -s "" -w "$W" "$D/$CELL.gds"
check "ihp: -g GDS.GZ"                     0 "$SAK" -g -w "$W/gz" "$W/gz/$CELL.gds.gz"

# -D runs rule decks instead of a suite, activ and gatpoly carry the fill and
# density rules a single cell fails, and a space after a comma is dropped
check "ihp: -g -D cont"                    0 "$SAK" -g -D cont -w "$W" "$D/$CELL.gds"
check "ihp: -D runs the given deck"        0 bash -c "grep -q -x 'Deck: cont' '$W/$CELL.gdscheck.drc/$CELL.drc.log'"
check "ihp: -g -D activ,gatpoly density"   1 "$SAK" -g -D "activ, gatpoly" -w "$W" "$D/$CELL.gds"
check "ihp: -D joins the deck list"        0 bash -c "grep -q -x 'Deck: activ,gatpoly' '$W/$CELL.gdscheck.drc/$CELL.drc.log'"
check "ihp: -g -D empty derives the suite" 0 "$SAK" -g -D "" -w "$W" "$D/$CELL.gds"

# a violation the PDK waives (V1.c1 in a cell named like an IHP SRAM macro) stays
# in the report but must not fail the run
check "ihp: -g passes a waived violation"  0 "$SAK" -g -w "$W" "$D/sg13g2_waived_via.gds"
check "ihp: waived violation reported"     0 bash -c "grep -q '<tags>waived</tags>' '$W/sg13g2_waived_via.gdscheck.drc/sg13g2_waived_via.lyrdb'"

# -c removes the gdscheck run dirs as well
W4=$WORKDIR/ihp_clean
mkdir -p "$W4"
check "ihp: -g run before -c"              0 "$SAK" -g -w "$W4" "$D/$CELL.gds"
check "ihp: -c removes gdscheck run dir"   0 bash -c "'$SAK' -m -c -w '$W4' '$D/$CELL.gds' > /dev/null 2>&1 && [ ! -d '$W4/$CELL.gdscheck.drc' ]"

# engine selection: the last -m/-k/-b/-g flag wins
W2=$WORKDIR/ihp_lastflag
mkdir -p "$W2"
check "ihp: last engine flag wins (-k -m)" 0 "$SAK" -k -m -w "$W2" "$D/$CELL.gds"
check "ihp: (-k -m) ran Magic only"        0 bash -c "[ -f '$W2/$CELL.magic.drc/$CELL.magic.drc.rpt' ] && [ ! -d '$W2/$CELL.klayout.drc' ]"
check "ihp: last engine flag wins (-m -k)" 0 "$SAK" -m -k -w "$W2/k" "$D/$CELL.gds"
check "ihp: (-m -k) ran KLayout only"      0 bash -c "[ -d '$W2/k/$CELL.klayout.drc' ] && [ ! -d '$W2/k/$CELL.magic.drc' ]"
check "ihp: last engine flag wins (-b -g)" 0 "$SAK" -b -g -w "$W2/g" "$D/$CELL.gds"
check "ihp: (-b -g) ran gdscheck only"     0 bash -c "[ -d '$W2/g/$CELL.gdscheck.drc' ] && [ ! -d '$W2/g/$CELL.magic.drc' ] && [ ! -d '$W2/g/$CELL.klayout.drc' ]"

# positional auto-derive (the cellname is resolved against the current dir only)
mkdir -p "$W/auto"
cp "$D/$CELL.gds" "$W/auto/$CELL.gds"
check "ihp: auto-derive in current dir"    0 bash -c "cd '$W/auto'  && '$SAK' -m '$CELL'"

# KLayout-drawn layouts use the <cell>.klay.gds naming convention, the .klay marker is
# stripped for the cell name. The stored sg13g2_inv_1.klay.gds was saved by KLayout with
# library context, so it carries extra top cells ($$$CONTEXT_INFO$$$) that the GDS top
# cell guard must tolerate.
W3=$WORKDIR/ihp_klay
mkdir -p "$W3" "$W3/auto"
check "ihp: -m on .klay.gds"               0 "$SAK" -m -w "$W3" "$D/$CELL.klay.gds"
check "ihp: report uses stripped name"     0 bash -c "grep -q 'COUNT: 0' '$W3/$CELL.magic.drc/$CELL.magic.drc.rpt'"
check "ihp: -k on .klay.gds"               0 "$SAK" -k -w "$W3" "$D/$CELL.klay.gds"
check "ihp: -g on .klay.gds"               0 "$SAK" -g -w "$W3" "$D/$CELL.klay.gds"
cp "$D/$CELL.klay.gds" "$W3/auto/$CELL.klay.gds"
check "ihp: auto-derive finds .klay.gds"   0 bash -c "cd '$W3/auto' && '$SAK' -m '$CELL'"

# guard checks (invalid input combinations a designer should not use)
check "guard: no arguments"                3 "$SAK"
check "guard: nonexistent cellname"        2 "$SAK" -m does_not_exist_42
check "guard: unknown layout file format"  5 "$SAK" -m -w "$W" "$W/bad.xyz"
check "guard: unknown -l DRC level"        3 "$SAK" -k -l bogus -w "$W" "$D/$CELL.gds"
check "guard: --extra-rules with precheck" 3 "$SAK" -k -l precheck --extra-rules -w "$W" "$D/$CELL.gds"
check "guard: --extra-rules without KLayout" 3 "$SAK" -g --extra-rules -w "$W" "$D/$CELL.gds"
check "guard: -b --extra-rules with MAG layout" 5 "$SAK" -b --extra-rules -w "$W" "$D/$CELL.mag"
check "guard: -j 0"                        3 "$SAK" -k -j 0 -w "$W" "$D/$CELL.gds"
check "guard: -j not a number"             3 "$SAK" -k -j abc -w "$W" "$D/$CELL.gds"
check "guard: -k with MAG layout"          5 "$SAK" -k -w "$W" "$D/$CELL.mag"
check "guard: -b with MAG falls back"      0 "$SAK" -b -w "$W" "$D/$CELL.mag"
check "guard: -f pattern '*' (top cell)"   3 "$SAK" -m -f '*' -w "$W" "$D/$CELL.gds"
check "guard: -f pattern on the top cell"  3 "$SAK" -m -f 'sg13g2_inv*' -w "$W" "$D/$CELL.gds"
check "guard: -f '*' on a GDS.GZ"          3 "$SAK" -m -f '*' -w "$W/gz" "$W/gz/$CELL.gds.gz"
check "guard: -f negated set [!...]"       3 "$SAK" -m -f '[!s]*' -w "$W" "$D/$CELL.gds"
check "guard: second -f on the top cell"   3 "$SAK" -m -f 'via*' -f 'sg13g2_inv*' -w "$W" "$D/$CELL.gds"
check "guard: first -f on the top cell"    3 "$SAK" -m -f 'sg13g2_inv*' -f 'via*' -w "$W" "$D/$CELL.gds"
check "guard: -f none clears the others"  3 "$SAK" -m -f 'drc_errors_sub' -f none -w "$W" "$D/drc_errors.gds"
check "guard: -f ignored for a MAG layout" 0 "$SAK" -m -f '*' -w "$W" "$D/$CELL.mag"
check "guard: -g with MAG layout"          5 "$SAK" -g -w "$W" "$D/$CELL.mag"
check "guard: unknown -s gdscheck suite"   3 "$SAK" -g -s bogus -w "$W" "$D/$CELL.gds"
check "guard: unknown -D gdscheck deck"    3 "$SAK" -g -D cont,bogus -w "$W" "$D/$CELL.gds"
check "guard: -s and -D together"          3 "$SAK" -g -s core -D cont -w "$W" "$D/$CELL.gds"
check "guard: GDS top cell mismatch (-m)"  7 "$SAK" -m -w "$W" "$D/${CELL}_wrongtop.gds"
check "guard: GDS top cell mismatch (-k)"  7 "$SAK" -k -w "$W" "$D/${CELL}_wrongtop.gds"
check "guard: GDS top cell mismatch (-g)"  7 "$SAK" -g -w "$W" "$D/${CELL}_wrongtop.gds"
check "guard: PDK_ROOT not set"            8 env PDK_ROOT= "$SAK" -m -w "$W" "$D/$CELL.gds"
check "guard: PDK not set"                 8 env PDK= "$SAK" -m -w "$W" "$D/$CELL.gds"
check "guard: PDKPATH not set"             8 env PDKPATH= "$SAK" -m -w "$W" "$D/$CELL.gds"
check "guard: unsupported PDK"             6 env PDK=nonexistent_pdk "$SAK" -m -w "$W" "$D/$CELL.gds"
check "guard: magic not in PATH"           4 env PATH=/usr/bin:/bin "$SAK" -m -w "$W" "$D/$CELL.gds"
check "guard: klayout not in PATH"         4 env PATH=/usr/bin:/bin "$SAK" -k -w "$W" "$D/$CELL.gds"
check "guard: gdscheck not in PATH"        4 env PATH=/usr/bin:/bin "$SAK" -g -w "$W" "$D/$CELL.gds"

# long options: parse_options must turn every one into its letter with the same value, which the debug output shows. Without PDK the runs stop after the flags.
SHORT=$(env PDK= "$SAK" -d -c -l regular -R -s density -D "a b" -j 2 -f 'via*' -f --clean -p -w "$W" x 2>&1); RC_SHORT=$?
LONG=$(env PDK= "$SAK" --debug --clean --level regular --no-recommended --suite density --decks "a b" --jobs 2 --flatten 'via*' --flatten --clean --flatten-pdk --workdir "$W" x 2>&1); RC_LONG=$?
LONG_EQ=$(env PDK= "$SAK" --debug --clean --level=regular --no-recommended --suite=density --decks="a b" --jobs=2 --flatten='via*' --flatten=--clean --flatten-pdk --workdir="$W" x 2>&1); RC_EQ=$?
check "long options: same flags as the letters" 0 [ "$RC_SHORT/$SHORT" = "8/$LONG" ]
check "long options: --name=value form"         0 [ "$RC_LONG/$LONG" = "$RC_EQ/$LONG_EQ" ]
check "long options: mixed DRC run"        0 "$SAK" -c --engine=klayout --level precheck -w "$W" "$D/$CELL.gds"
# --engine has no letter of its own. With the tools missing in PATH, the message names the first tool of the selected engine, which must be the one of the engine letter.
for pair in -m:magic -k:klayout -g:gdscheck -i:davinci; do
    SHORT=$(env PATH=/usr/bin:/bin "$SAK" "${pair%%:*}" -w "$W" "$D/$CELL.gds" 2>&1)
    LONG=$(env PATH=/usr/bin:/bin "$SAK" --engine "${pair#*:}" -w "$W" "$D/$CELL.gds" 2>&1)
    check "long options: --engine ${pair#*:} is ${pair%%:*}" 0 [ "$SHORT" = "$LONG" ]
done
# both engines: with stand-ins for the tools of Magic, KLayout is the missing one
mkdir -p "$W/fake"
for tool in magic; do printf '#!/bin/sh\nexit 0\n' > "$W/fake/$tool"; chmod +x "$W/fake/$tool"; done
for engine in magic,klayout klayout,magic; do
    check "long options: --engine $engine needs KLayout too" 0 bash -c "env PATH='$W/fake':/usr/bin:/bin '$SAK' --engine $engine -w '$W' '$D/$CELL.gds' 2>&1 | grep -qi klayout"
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
check "guard: unknown letter"              3 "$SAK" -x -m -w "$W" "$D/$CELL.gds"
check "guard: unknown letter is named"     0 bash -c "'$SAK' -x -m -w '$W' '$D/$CELL.gds' 2>&1 | grep -q -F 'Unknown option -x'"
check "guard: letter without its value"    0 bash -c "out=\$('$SAK' -w 2>&1); [ \$? -eq 3 ] && printf '%s' \"\$out\" | grep -q -F 'Option -w needs a value'"
check "guard: letter behind the cell"      3 "$SAK" -m -w "$W" "$D/$CELL.gds" -k
check "guard: letter behind it is named"   0 bash -c "'$SAK' -m -w '$W' '$D/$CELL.gds' -k 2>&1 | grep -q -F 'Option -k must be placed before the cell name'"
check "guard: --json names the letter"     0 bash -c "'$SAK' --json -x -m -w '$W' '$D/$CELL.gds' 2> /dev/null | python3 -c 'import json, sys; o = json.load(sys.stdin); sys.exit(not (o[\"status\"] == \"error\" and o[\"exit_code\"] == 3 and \"-x\" in o[\"error\"]))'"

# a stand-in gdscheck covers what a real run on a small cell cannot provoke: exit
# code 3 of a run that left rules unchecked for lack of memory, gdscheck 0.1,
# which exits 0 even on violations, a PDK it has no rules for (it has them for
# every PDK of this test), and the thread count it is given
STUB=$WORKDIR/gdscheck_stub
mkdir -p "$STUB"
cat > "$STUB/gdscheck" << 'EOF'
#!/bin/sh
case "$1" in
    --version) echo "gdscheck ${STUB_VERSION:-0.2.0}" ;;
    list-suites) [ -n "$STUB_NO_SUITES" ] || echo "core  - stub" ;;
    run)
        [ -n "$STUB_ARGS" ] && echo "$*" > "$STUB_ARGS"
        while [ $# -gt 0 ]; do
            [ "$1" = "--report" ] && echo "<item><tags>skipped</tags></item>" > "$2"
            shift
        done
        exit "${STUB_RC:-0}" ;;
esac
EOF
chmod +x "$STUB/gdscheck"
check "guard: gdscheck run incomplete"     7 env PATH="$STUB:$PATH" STUB_RC=3 "$SAK" -g -w "$W/stub" "$D/$CELL.gds"
check "guard: gdscheck 0.1 rejected"       4 env PATH="$STUB:$PATH" STUB_VERSION=0.1.2 "$SAK" -g -w "$W/stub" "$D/$CELL.gds"
check "guard: gdscheck lacks the PDK"      6 env PATH="$STUB:$PATH" STUB_NO_SUITES=1 "$SAK" -g -w "$W/stub" "$D/$CELL.gds"
check "ihp: -g -j 3 run"                   0 env PATH="$STUB:$PATH" STUB_ARGS="$W/stub/args_j3" "$SAK" -g -j 3 -w "$W/stub" "$D/$CELL.gds"
check "ihp: -j 3 gives gdscheck 3 threads" 0 grep -q -w -e "--threads 3" "$W/stub/args_j3"
check "ihp: -g run without -j"             0 env PATH="$STUB:$PATH" STUB_ARGS="$W/stub/args_default" "$SAK" -g -w "$W/stub" "$D/$CELL.gds"
check "ihp: gdscheck counts its threads"   0 grep -q -w -e "--threads 0" "$W/stub/args_default"
# no gdscheck level suite holds the recommended rules, so -R keeps the suite
check "ihp: -g -R -l regular run"          0 env PATH="$STUB:$PATH" STUB_ARGS="$W/stub/args_R" "$SAK" -g -R -l regular -w "$W/stub" "$D/$CELL.gds"
check "ihp: -R keeps the main suite"       0 grep -q -w -e "--suite main" "$W/stub/args_R"

# ============================================================================
# ihp-sg13cmos5l
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13cmos5l > /dev/null 2>&1

D=$DIR/ihp-sg13cmos5l
CELL=sg13cmos5l_inv_1
W=$WORKDIR/cmos5l
mkdir -p "$W"

check "cmos5l: -m GDS"                     0 "$SAK" -m -w "$W" "$D/$CELL.gds"
check "cmos5l: -k macro (default level)"   0 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "cmos5l: macro checks Pad.fR_M1"     0 bash -c "grep -q -F '<name>Pad.fR_M1</name>' '$W/$CELL.klayout.drc'/*.lyrdb"
check "cmos5l: -k -R macro"                0 "$SAK" -k -R -w "$W/rec" "$D/$CELL.gds"
check "cmos5l: -R macro has no recommended" 0 bash -c "! find '$W/rec/$CELL.klayout.drc' -name '*.lyrdb' -exec grep -q -E '$REC' {} +"
# the pad cell of ihp-sg13g2 on TopMetal1, since ihp-sg13cmos5l has no TopMetal2
check "cmos5l: -k pad fails Pad.fR"        1 "$SAK" -k -w "$W/pad" "$D/pad_recommended.gds"
check "cmos5l: -k -R pad is clean"         0 "$SAK" -k -R -w "$W/pad_R" "$D/pad_recommended.gds"
check "cmos5l: -k -l precheck"             0 "$SAK" -k -l precheck -w "$W" "$D/$CELL.gds"
cp -r "$WORKDIR/ihp/extra" "$W/extra"
check "cmos5l: -k small area passes macro"  0 "$SAK" -k -w "$W/extra" "$W/extra/small_area.gds"
check "cmos5l: -k --extra-rules finds M1.d" 1 "$SAK" -k --extra-rules -w "$W/extra" "$W/extra/small_area.gds"
check "cmos5l: -k -l regular density"      1 "$SAK" -k -l regular -w "$W" "$D/$CELL.gds"
check "cmos5l: -b runs both engines"       0 "$SAK" -b -w "$W" "$D/$CELL.gds"
check "cmos5l: -g macro (default level)"   0 "$SAK" -g -w "$W" "$D/$CELL.gds"
check "cmos5l: -g -l regular density"      1 "$SAK" -g -l regular -w "$W" "$D/$CELL.gds"
# the CMOS5L IO pad, as for ihp-sg13g2 above
mkdir -p "$W/io"
sed -e 's/sg13g2_io/sg13cmos5l_io/g' -e 's/sg13g2_IOPadVss/sg13cmos5l_IOPadVss/g' "$WORKDIR/ihp/io/cut.py" > "$W/io/cut.py"
IO_DIR=$W/io klayout -b -r "$W/io/cut.py" >> "$LOG" 2>&1
check "cmos5l: IO pad fails without -p"    1 "$SAK" -m -w "$W/io" "$W/io/sg13cmos5l_IOPadVss.gds"
check "cmos5l: IO pad is clean with -p"    0 "$SAK" -m -p -w "$W/io_p" "$W/io/sg13cmos5l_IOPadVss.gds"
# a bond pad in a subcell under an empty top cell, as the chip template draws it: Magic's Slt.c exempts TopMetal1 under Passiv and dfpad
# (IHP-GmbH/IHP-Open-PDK#1465), so the pad must pass while the bare plate fails, which drc catchup finds in the subcell
mkdir -p "$W/slt"
cat > "$W/slt/plates.py" <<'PY'
import klayout.db as db
for name, layers in (("slt_pad", ((126, 0), (9, 0), (41, 0))), ("slt_plate", ((126, 0),))):
    ly = db.Layout()
    ly.dbu = 0.001
    top, sub = ly.create_cell(name), ly.create_cell(name + "_sub")
    for layer in layers:
        sub.shapes(ly.layer(*layer)).insert(db.Box(0, 0, 40000, 40000))
    top.insert(db.CellInstArray(sub.cell_index(), db.Trans()))
    ly.write(name + ".gds")
PY
(cd "$W/slt" && python3 plates.py >> "$LOG" 2>&1)
check "cmos5l: -m passes a bond pad"       0 "$SAK" -m -w "$W/slt" "$W/slt/slt_pad.gds"
check "cmos5l: -m fails a bare plate"      1 "$SAK" -m -w "$W/slt" "$W/slt/slt_plate.gds"
check "cmos5l: Magic reports Slt.c"        0 grep -q -F "(Slt.c)" "$W/slt/slt_plate.magic.drc/slt_plate.magic.drc.rpt"

# ============================================================================
# gf180mcuD
# note: the isolated 5V standard cell violates the dualgate rules DF.13_MV
# and DF.14_MV (satisfied only by row composition), so every KLayout level
# and every gdscheck suite with the dualgate deck reports errors. This is
# expected and proves the violation detection.
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh gf180mcuD > /dev/null 2>&1

D=$DIR/gf180mcuD
CELL=gf180mcu_fd_sc_mcu7t5v0__inv_1
W=$WORKDIR/gf180
mkdir -p "$W"

check "gf180: -m GDS"                      0 "$SAK" -m -w "$W" "$D/$CELL.gds"
check "gf180: no --extra-rules"            3 "$SAK" -k --extra-rules -w "$W" "$D/$CELL.gds"
check "gf180: -k macro reports DF errors"  1 "$SAK" -k -w "$W" "$D/$CELL.gds"
check "gf180: klayout report written"      0 bash -c "[ -f '$W/$CELL.klayout.drc/$CELL.lyrdb' ]"
check "gf180: -k -l precheck"              1 "$SAK" -k -l precheck -w "$W" "$D/$CELL.gds"
check "gf180: -k -l regular"               1 "$SAK" -k -l regular -w "$W" "$D/$CELL.gds"
check "gf180: -b combines the verdicts"    1 "$SAK" -b -w "$W" "$D/$CELL.gds"
check "gf180: -k -j 1 reports DF errors"   1 "$SAK" -k -j 1 -w "$W/j1" "$D/$CELL.gds"
check "gf180: -g macro reports DF errors"  1 "$SAK" -g -w "$W" "$D/$CELL.gds"
check "gf180: gdscheck report written"     0 bash -c "[ -f '$W/$CELL.gdscheck.drc/$CELL.lyrdb' ]"
check "gf180: -g -l precheck"              1 "$SAK" -g -l precheck -w "$W" "$D/$CELL.gds"
check "gf180: precheck runs the core suite" 0 bash -c "grep -q '^Suite: core' '$W/$CELL.gdscheck.drc/$CELL.drc.log'"
check "gf180: -g -s antenna"               0 "$SAK" -g -s antenna -w "$W" "$D/$CELL.gds"
check "gf180: -g -s precheck is unknown"   3 "$SAK" -g -s precheck -w "$W" "$D/$CELL.gds"
check "gf180: -g -D comp DF errors"        1 "$SAK" -g -D comp -w "$W" "$D/$CELL.gds"
check "gf180: -g -D poly2"                 0 "$SAK" -g -D poly2 -w "$W" "$D/$CELL.gds"
# a block without COMP: DCF.1a is chip fill, so only regular reports it
check "gf180: no COMP, -k macro"            0 "$SAK" -k -w "$W" "$D/no_comp.gds"
check "gf180: no COMP, -k -l precheck"      0 "$SAK" -k -l precheck -w "$W" "$D/no_comp.gds"
check "gf180: no COMP, -k -l regular"       1 "$SAK" -k -l regular -w "$W" "$D/no_comp.gds"
# every report lists the rule name, only a finding has it as its category
check "gf180: no COMP, regular has DCF.1a"  0 bash -c "grep -Eq \"<category>'?DCF\\.1a'?</category>\" '$W/no_comp.klayout.drc/no_comp.lyrdb'"

# ============================================================================
# sky130A
# note: Magic DRC flags the missing-tap rules (nwell.4, LU.2, LU.3) on a
# standard cell in isolation (taps sit in separate tap cells), so -m is
# expected DIRTY. The KLayout decks are clean on this cell.
# gdscheck reports the same three rules in its core and main suites (-g macro
# and regular), its precheck suite is clean.
# note: Magic DRC on a .mag layout is also covered by test 055.
# ============================================================================

# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1

D=$DIR/sky130A
CELL=sky130_fd_sc_hd__inv_1
W=$WORKDIR/sky130

# per-level runs in separate work dirs so the report gating can be asserted
mkdir -p "$W/pre" "$W/mac" "$W/reg"

check "sky130: -m GDS reports tap errors"  1 "$SAK" -m -w "$W" "$D/$CELL.gds"
check "sky130: -k -l precheck"             0 "$SAK" -k -l precheck -w "$W/pre" "$D/$CELL.gds"
check "sky130: precheck runs FEOL+BEOL"    0 bash -c "[ -f '$W/pre/$CELL.klayout.drc.feol.xml' ] && [ -f '$W/pre/$CELL.klayout.drc.beol.xml' ]"
check "sky130: precheck gates aux decks"   0 bash -c "[ ! -f '$W/pre/$CELL.klayout.drc.pincheck.xml' ] && [ ! -f '$W/pre/$CELL.klayout.drc.zeroarea.xml' ] && [ ! -f '$W/pre/$CELL.klayout.drc.density.xml' ]"
check "sky130: -k macro (default level)"   0 "$SAK" -k -w "$W/mac" "$D/$CELL.gds"
check "sky130: macro adds pin/zero-area"   0 bash -c "[ -f '$W/mac/$CELL.klayout.drc.pincheck.xml' ] && [ -f '$W/mac/$CELL.klayout.drc.zeroarea.xml' ]"
check "sky130: macro gates density"        0 bash -c "[ ! -f '$W/mac/$CELL.klayout.drc.density.xml' ]"
check "sky130: -k -l regular"              0 "$SAK" -k -l regular -w "$W/reg" "$D/$CELL.gds"
check "sky130: regular adds density"       0 bash -c "[ -f '$W/reg/$CELL.klayout.drc.density.xml' ]"
check "sky130: -b combines the verdicts"   1 "$SAK" -b -w "$W" "$D/$CELL.gds"
check "sky130: -k -l regular -j 1"         0 "$SAK" -k -l regular -j 1 -w "$W/reg1" "$D/$CELL.gds"
# the sky130 decks have no recommended rules, -R changes nothing
check "sky130: -k -l regular -R"           0 "$SAK" -k -l regular -R -w "$W/regR" "$D/$CELL.gds"
# the pin check exits non-zero when it finds something, that is a finding (exit 1), not a failed run (exit 7)
check "sky130: -k reports a pin finding"   1 "$SAK" -k -w "$W/pin" "$D/sky130_pin_without_drawing.gds"
check "sky130: -g reports tap errors"      1 "$SAK" -g -w "$W" "$D/$CELL.gds"
check "sky130: -g -l precheck"             0 "$SAK" -g -l precheck -w "$W" "$D/$CELL.gds"
check "sky130: precheck runs its suite"    0 bash -c "grep -q '^Suite: precheck' '$W/$CELL.gdscheck.drc/$CELL.drc.log'"
check "sky130: -g -l regular"              1 "$SAK" -g -l regular -w "$W" "$D/$CELL.gds"
# sky130A has no read_*_gds.tcl lists: -p warns and Magic reads the layout as it is
check "sky130: -p without PDK lists"       1 bash -c "'$SAK' -m -p -w '$W/p' '$D/$CELL.gds' > '$W/p.out' 2>&1"
check "sky130: -p warns about no lists"    0 grep -q 'has no flatglob lists' "$W/p.out"

# ============================================================================
# summary
# ============================================================================

if [ "$FAIL" -ne 0 ]; then
    echo "[ERROR] Test <sak-drc.sh regression> FAILED! $PASS passed, $FAIL failed. Check the log file $LOG for details."
    exit 1
else
    echo "[INFO] Test <sak-drc.sh regression> passed ($PASS checks)."
    exit 0
fi
