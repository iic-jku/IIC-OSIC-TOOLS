#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if DaVinci DRC (sak-drc.sh -i) finds the same violated rules as KLayout for both IHP PDKs, on a clean inverter and on a layout with known errors, if it passes the rule groups of each level and of -R, the rule values and -j to the deck, and if it refuses what it cannot check.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

# not named ERROR, which sak-pdk-script.sh sets to 0
FAILED=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CELLS=$DIR/../24
WORKDIR=${RUNS_DIR}/${RAND}/91

# allow testing a not-yet-installed script version
SAK_DRC=${SAK_DRC:-sak-drc.sh}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    FAILED=1
}

# run sak-drc.sh and compare its exit code: expect <name> <exit code> <arguments>
expect() {
    local name=$1 want=$2 rc
    shift 2
    "$SAK_DRC" "$@" > "$WORKDIR/$name.log" 2>&1
    rc=$?
    [ "$rc" -eq "$want" ] || fail "$name: exit code $rc instead of $want."
}

# the violated rules of all reports in a run dir, one per line
rules() {
    python3 - "$1" <<'PYEOF'
import glob
import sys
import klayout.rdb as rdb
found = set()
for path in glob.glob(sys.argv[1] + "/**/*.lyrdb", recursive=True):
    db = rdb.ReportDatabase("test")
    db.load(path)
    found |= {c.name() for c in db.each_category() if c.num_items()}
print("\n".join(sorted(found)))
PYEOF
}

# A layout that violates rules of several tables. The geometry layers exist in both PDKs, and TopMetal2 is a forbidden layer of ihp-sg13cmos5l only.
python3 - <<'PYEOF' || fail "The test layout was not written."
import klayout.db as db
ly = db.Layout()
ly.dbu = 0.001
top = ly.create_cell("errors")
def box(layer, *c):
    top.shapes(ly.layer(layer, 0)).insert(db.DBox(*c))
box(8, 0, 0, 1, 1)             # Metal1, spacing 0.05 um
box(8, 1.05, 0, 2.05, 1)
box(10, 0, 3, 0.1, 6)          # Metal2, width 0.1 um
box(5, 4, 0, 4.05, 2)          # GatPoly, width 0.05 um
box(6, 8, 0, 8.2, 0.2)         # Cont, size and no Metal1
box(126, 20, 0, 21, 1)         # TopMetal1, width 1 um
box(134, 40, 0, 45, 5)         # TopMetal2
ly.write("errors.gds")
PYEOF

for PDK_NAME in ihp-sg13g2 ihp-sg13cmos5l; do
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$PDK_NAME" > /dev/null 2>&1
    P=${PDK_NAME#ihp-}
    INV=$CELLS/$PDK_NAME/${P}_inv_1.gds

    expect "$P-inv" 0 -i -w "$P" "$INV"
    expect "$P-inv-precheck" 0 -i -l precheck -w "$P/precheck" "$INV"
    # a single cell fails the chip-level density rules
    expect "$P-inv-regular" 1 -i -l regular -w "$P/regular" "$INV"
    # one rule each of the main, density and antenna rules
    for rule in M1.a M1.j Ant.a; do
        grep -qF "<name>$rule</name>" "$P/regular/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: $rule is not checked at level regular."
        [ "$rule" = "M1.a" ] || ! grep -qF "<name>$rule</name>" "$P/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: $rule is checked at level macro."
    done
    # an extra rule of the deck (--maximal), which regular leaves out
    ! grep -qF "<name>Cnt.b1</name>" "$P/regular/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: the extra rule Cnt.b1 is checked at level regular."
    # -R leaves out the recommended rules: rule names ending in R, which a report names also without a finding
    grep -qF "<name>Pad.fR_M1</name>" "$P/regular/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: the recommended rule Pad.fR_M1 is not checked at level regular."
    expect "$P-inv-regular-R" 1 -i -l regular -R -w "$P/regular-R" "$INV"
    ! grep -qE "<name>[^<]*R(_[A-Za-z0-9]+)?</name>" "$P/regular-R/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: -R left recommended rules in."
    # a pad cell that fails only recommended rules, so -R turns the verdict
    expect "$P-pad" 1 -i -w "$P/pad" "$CELLS/$PDK_NAME/pad_recommended.gds"
    expect "$P-pad-R" 0 -i -R -w "$P/pad-R" "$CELLS/$PDK_NAME/pad_recommended.gds"

    # -j limits the CPUs the deck plans with, and a gzipped layout is read directly
    gzip -c errors.gds > "$P/errors.gds.gz"
    expect "$P-errors" 1 -i -j 1 -w "$P" "$P/errors.gds.gz"
    threads=$(grep -o "of [0-9]* threads" "$P/errors.davinci.drc/errors.drc.log" | head -n 1 | tr -dc '0-9')
    [ "${threads:-0}" -eq 1 ] || fail "$PDK_NAME: -j 1 did not limit DaVinci to 1 CPU (its plan: of ${threads:-no} threads)."
    expect "$P-errors-klayout" 1 -k -w "$P" errors.gds
    rules "$P/errors.davinci.drc" > "$P/davinci.txt"
    rules "$P/errors.klayout.drc" > "$P/klayout.txt"
    [ "$(wc -l < "$P/davinci.txt")" -ge 5 ] || fail "$PDK_NAME: DaVinci finds too few violated rules."
    diff "$P/klayout.txt" "$P/davinci.txt" > "$P/rules.diff" || fail "$PDK_NAME: DaVinci and KLayout find different rules, see $WORKDIR/$P/rules.diff."

    "$SAK_DRC" --json -i -w "$P/json" errors.gds > "$P/result.json" 2> "$P/json.log"
    total=$(python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print(d["total"] if d["status"] == "findings" and d["reports"][0]["engine"] == "davinci" else "none")' "$P/result.json")
    grep -q "DaVinci $total DRC errors found" "$P/json.log" || fail "$PDK_NAME: wrong JSON result (total $total)."
done
grep -q -x "CMOS5L.FORB.TopMetal2" sg13cmos5l/davinci.txt || fail "TopMetal2 is not reported for ihp-sg13cmos5l."

# A stub deck first on the PATH records the arguments and the number of CPUs it may use, and answers as STUB_MODE says:
# "<verdict line: passed, failed or none> <number of markers, all on one line> <exit code>"
STUB=$WORKDIR/stub
mkdir -p "$STUB"
cat > "$STUB/davinci-drc-ihp" <<'STUBEOF'
#!/bin/bash
read -r verdict markers rc <<< "$STUB_MODE"
for a in "$@"; do
    case "$a" in
        --run_dir=*) run_dir=${a#--run_dir=} ;;
        --topcell=*) top=${a#--topcell=} ;;
    esac
done
printf '%s\n' "$@" > "$STUB_ARGS"
python3 -c 'import os; print(len(os.sched_getaffinity(0)))' > "$STUB_ARGS.cpus"
items=""
for _ in $(seq "$markers"); do items="$items<item><category>'M1.a'</category><cell>$top</cell><values><value>box: (0,0;1,1)</value></values></item>"; done
printf '<?xml version="1.0" encoding="utf-8"?>\n<report-database>\n <generator>davinci</generator>\n <top-cell>%s</top-cell>\n <categories><category><name>M1.a</name></category></categories>\n <cells><cell><name>%s</name></cell></cells>\n <items>%s</items>\n</report-database>\n' "$top" "$top" "$items" > "$run_dir/stub.lyrdb"
case "$verdict" in
    passed) echo "--- Davinci DRC Check Passed: No DRC violations detected in the layout. ---" ;;
    failed) echo "--- Davinci DRC Check Failed: Violations were detected in the layout. ---" ;;
esac
exit "$rc"
STUBEOF
chmod +x "$STUB/davinci-drc-ihp"
export STUB_ARGS="$WORKDIR/stub.args"

# run sak-drc.sh with the stub deck, without the records of an earlier run: stub <STUB_MODE> <name> <exit code> <arguments>
stub() {
    rm -f "$STUB_ARGS" "$STUB_ARGS.cpus"
    PATH="$STUB:$PATH" STUB_MODE=$1 expect "${@:2}"
}

# the deck got exactly the arguments of a run on errors.gds in stub/$P plus the given level flags: deck_args <name> <flags>
deck_args() {
    local name=$1
    shift
    printf '%s\n' "--process=$P" "--drc_json=$PDKPATH/libs.tech/klayout/python/${P}_pycell_lib/${P}_tech_mod.json" "--path=errors.gds" \
        "--topcell=errors" "--run_dir=$(realpath -m "stub/$P")/errors.davinci.drc" "--device=cpu" "$@" | sort > "$WORKDIR/$name.want"
    sort "$STUB_ARGS" 2> /dev/null | diff "$WORKDIR/$name.want" - > "$WORKDIR/$name.diff" || fail "$name: the deck got other arguments, see $WORKDIR/$name.diff."
}

CPUS=$(python3 -c 'import os; print(len(os.sched_getaffinity(0)))')
for PDK_NAME in ihp-sg13g2 ihp-sg13cmos5l; do
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$PDK_NAME" > /dev/null 2>&1
    P=${PDK_NAME#ihp-}
    # a report of an earlier run in the run dir is not counted
    mkdir -p "stub/$P/errors.davinci.drc"
    echo "<item></item>" > "stub/$P/errors.davinci.drc/old.lyrdb"
    stub "passed 0 0" "$P-stub-precheck" 0 -i -l precheck -w "stub/$P" errors.gds
    deck_args "$P-stub-precheck" --minimum_drc --no_density --no_recommended
    [ "$(cat "$STUB_ARGS.cpus")" -eq "$CPUS" ] || fail "$PDK_NAME: without -j the deck may not use all $CPUS CPUs."
    stub "passed 0 0" "$P-stub-macro" 0 -i -l macro -j 1 -w "stub/$P" errors.gds
    deck_args "$P-stub-macro" --no_density
    [ "$(cat "$STUB_ARGS.cpus")" -eq 1 ] || fail "$PDK_NAME: -j 1 did not limit the deck to 1 CPU."
    stub "failed 3 1" "$P-stub-regular" 1 -i -l regular -w "stub/$P" errors.gds
    deck_args "$P-stub-regular" --antenna
    grep -q "DaVinci 3 DRC errors found" "$WORKDIR/$P-stub-regular.log" || fail "$P-stub-regular: 3 markers on one line are not counted as 3."
    # -R adds --no_recommended, which precheck has anyway
    stub "passed 0 0" "$P-stub-precheck-R" 0 -i -l precheck -R -w "stub/$P" errors.gds
    deck_args "$P-stub-precheck-R" --minimum_drc --no_density --no_recommended
    stub "passed 0 0" "$P-stub-macro-R" 0 -i -l macro -R -w "stub/$P" errors.gds
    deck_args "$P-stub-macro-R" --no_density --no_recommended
    stub "passed 0 0" "$P-stub-regular-R" 0 -i -l regular -R -w "stub/$P" errors.gds
    deck_args "$P-stub-regular-R" --antenna --no_recommended
done

# a run whose verdict line disagrees with its exit code or its markers, or that has none, is a failed run
for mode in "none 1 1" "none 0 0" "passed 0 1" "passed 1 0" "failed 0 1" "failed 1 0"; do
    stub "$mode" "stub-${mode// /-}" 7 -i -w stub errors.gds
done

# a run without a verdict must not read as clean or as violations
cp errors.gds wrongtop.gds
expect "wrong-topcell" 7 -i -w wrong wrongtop.gds
echo "no layout" > broken.gds
expect "broken-layout" 7 -i -w broken broken.gds
touch cell.mag
expect "mag-layout" 5 -i cell.mag
# shellcheck source=/dev/null
source sak-pdk-script.sh sky130A > /dev/null 2>&1
expect "other-pdk" 6 -i errors.gds

if [ $FAILED -eq 1 ]; then
    [ -n "${DEBUG}" ] && tail -n 15 "$WORKDIR"/*.log
    echo "[ERROR] Test <DaVinci DRC with the IHP PDKs> FAILED."
    exit 1
else
    echo "[INFO] Test <DaVinci DRC with the IHP PDKs> passed."
    exit 0
fi
