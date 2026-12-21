#!/bin/bash
# SPDX-FileCopyrightText: 2026 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-ihp-info-json.py writes the die size, top cell, PDK commit and process of a chip into info.json, and
# refuses a layout without prBoundary or with a missing or off-center seal ring.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/86
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
INFO=${SAK_IHP_INFO_JSON:-sak-ihp-info-json.py}

# a PDK of its own, so the commit is known
COMMIT=0123456789abcdef0123456789abcdef01234567
mkdir -p pdks/ihp-sg13g2 pdks/ihp-sg13cmos5l
echo "$COMMIT" > pdks/ihp-sg13g2/COMMIT
echo "$COMMIT" > pdks/ihp-sg13cmos5l/COMMIT
export PDK_ROOT=$WORKDIR/pdks PDK=ihp-sg13g2 IIC_OSIC_TOOLS_VERSION=2099.01
ARGS=(--name chip1 --design-type M --license Apache-2.0 --repository https://github.com/example/chip1)

# check <name> <expected exit> <text the output has to contain> <arguments...>
check() {
    local name=$1 want=$2 text=$3 rc
    shift 3
    "$INFO" "$@" > out.txt 2>&1
    rc=$?
    if [ $rc -ne "$want" ] || ! grep -qF -- "$text" out.txt; then
        echo "[ERROR] $name: exit code $rc, expected $want and '$text'"
        [ -n "$DEBUG" ] && cat out.txt
        ERROR=1
    fi
}

# field <name> <python expression on the dict j that has to be true>
field() {
    if ! python3 -c "import json, sys; j = json.load(open('info.json')); sys.exit(0 if ($2) else 1)"; then
        echo "[ERROR] $1: info.json fails '$2'"
        [ -n "$DEBUG" ] && cat info.json
        ERROR=1
    fi
}

# a 1000 x 800 um die with a seal ring 32.2 um inside on all sides, as the IHP seal ring PCell draws it,
# and the variants the command has to refuse
python3 - <<'EOF'
import klayout.db as db

def chip(path, die=True, seal=(32.2, 32.2, 32.2, 32.2), tops=1):
    ly = db.Layout()
    ly.dbu = 0.001
    top = ly.create_cell("chip_top")
    w, h = 1000.0, 800.0
    if die:
        top.shapes(ly.layer(189, 4)).insert(db.DBox(0, 0, w, h))
    if seal:
        left, bottom, right, top_ = seal
        outer = db.DBox(left, bottom, w - right, h - top_)
        ring = db.Region(outer.to_itype(ly.dbu)) - db.Region(outer.enlarged(-5, -5).to_itype(ly.dbu))
        top.shapes(ly.layer(39, 0)).insert(ring)
    top.shapes(ly.layer(8, 0)).insert(db.DBox(100, 100, 200, 200))
    for i in range(1, tops):
        ly.create_cell(f"spare{i}").shapes(ly.layer(8, 0)).insert(db.DBox(0, 0, 1, 1))
    ly.write(path)

chip("good.gds")
chip("good.gds.gz")
chip("nodie.gds", die=False)
chip("noseal.gds", seal=None)
chip("moved.gds", seal=(30.0, 32.2, 34.4, 32.2))
chip("twotops.gds", tops=2)
EOF

check "chip" 0 "die 1000.0 x 800.0 um, seal ring 32.2 um inside" "${ARGS[@]}" good.gds
field "die" "j['sealring_x'] == 1000.0 and j['sealring_y'] == 800.0"
field "top cell" "j['top_cell_name'] == 'chip_top'"
field "PDK" "j['pdk_version'] == '$COMMIT' and j['dependencies']['IHP-Open-PDK'] == '$COMMIT' and j['process'] == 'SG13G2'"
field "fields" "j['name'] == 'chip1' and j['design_type'] == 'M' and j['technology'] == 'IHP' and j['license'] == 'Apache-2.0'"
field "tools" "j['tools']['container'] == 'IIC-OSIC-TOOLS 2099.01' and j['tools']['klayout']"
field "release" "j['release'] == {'gds': 'good.gds'}"
field "no placeholder" "'unique_id' not in j and 'trl' not in j"

check "gzipped GDS, optional fields" 0 "Written info.json" "${ARGS[@]}" --unique-id 1234 --trl 3 \
    --release-version v.1.0.0 --release-gds release/chip1.gds.gz --release-netlist release/chip1.cdl \
    --dependency libraries=sg13g2_stdcell --tool librelane=3.1.0 good.gds.gz
field "optional fields" "j['unique_id'] == '1234' and j['trl'] == 3 and j['dependencies']['libraries'] == 'sg13g2_stdcell' and j['tools']['librelane'] == '3.1.0'"
field "release block" "j['release'] == {'version': 'v.1.0.0', 'gds': 'release/chip1.gds.gz', 'netlist': 'release/chip1.cdl'}"

PDK=ihp-sg13cmos5l check "SG13CMOS5L" 0 "Written info.json" "${ARGS[@]}" good.gds
field "process" "j['process'] == 'SG13CMOS5L'"
PDK=sky130A check "not an IHP PDK" 3 "not an IHP PDK" "${ARGS[@]}" good.gds
check "PDK commit given" 0 "Written info.json" "${ARGS[@]}" --pdk-commit abcdef1 good.gds
field "given commit" "j['pdk_version'] == 'abcdef1'"
PDK_ROOT=/nonexistent check "no PDK commit" 2 "give --pdk-commit" "${ARGS[@]}" good.gds

rm -f info.json
check "no prBoundary" 1 "has no prBoundary" "${ARGS[@]}" nodie.gds
check "no seal ring" 1 "has no seal ring" "${ARGS[@]}" noseal.gds
check "seal ring off center" 1 "30.0, 32.2, 34.4 and 32.2 um" "${ARGS[@]}" moved.gds
if [ -e info.json ]; then
    echo "[ERROR] a refused layout wrote info.json"
    ERROR=1
fi
check "two top cells" 2 "has 2 top cells" "${ARGS[@]}" twotops.gds
check "top cell selected" 0 "top cell 'chip_top'" "${ARGS[@]}" -c chip_top twotops.gds
check "missing GDS" 2 "[ERROR]" "${ARGS[@]}" missing.gds
check "no name" 3 "--name" --design-type M --license Apache-2.0 --repository https://github.com/example/chip1 good.gds
check "no URL" 3 "needs a URL" --name chip1 --design-type M --license Apache-2.0 --repository example good.gds
check "standard output" 0 '"top_cell_name": "chip_top"' "${ARGS[@]}" -o - good.gds

if [ $ERROR -eq 0 ]; then
    echo "[INFO] Test sak-ihp-info-json.py passed."
    rm -rf "$WORKDIR"
fi

exit $ERROR
