#!/bin/bash
# SPDX-FileCopyrightText: 2026 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if DaVinci DRC (sak-drc.sh -i) finds the same violated rules as KLayout for both IHP PDKs, on a clean inverter and on a layout with known errors, and if it refuses what it cannot check.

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
        grep -q "<name>$rule" "$P/regular/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: $rule is not checked at level regular."
        [ "$rule" = "M1.a" ] || ! grep -q "<name>$rule" "$P/${P}_inv_1.davinci.drc"/*.lyrdb || fail "$PDK_NAME: $rule is checked at level macro."
    done

    # -j limits the CPUs, and a gzipped layout is read directly
    gzip -c errors.gds > "$P/errors.gds.gz"
    expect "$P-errors" 1 -i -j 2 -w "$P" "$P/errors.gds.gz"
    grep -q "of 2 threads" "$P/errors.davinci.drc/errors.drc.log" || fail "$PDK_NAME: -j 2 did not limit DaVinci to 2 CPUs."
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
