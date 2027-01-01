#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-ihp-info-json.py writes the die size, top cell, PDK commit and process of a chip into info.json, and
# refuses a layout without prBoundary, with shapes outside it or without a closed seal ring 32.2 um inside it, and
# placeholders, credentials and malformed options.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/086
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
INFO=${SAK_IHP_INFO_JSON:-sak-ihp-info-json.py}

# a PDK of its own, so the commit is known
COMMIT=0123456789abcdef0123456789abcdef01234567
mkdir -p pdks/ihp-sg13g2 pdks/ihp-sg13cmos5l
echo "$COMMIT" > pdks/ihp-sg13g2/COMMIT
echo "$COMMIT" > pdks/ihp-sg13cmos5l/COMMIT
export PDK_ROOT=$WORKDIR/pdks PDK=ihp-sg13g2 IIC_OSIC_TOOLS_VERSION=2099.01
ARGS=(--name chip1 --unique-id 1234 --design-type M --license Apache-2.0 --repository https://github.com/example/chip1
      --release-gds release/v.1.0.0/gds/chip1.gds.gz)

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
    if ! python3 -c "import json, sys; j = json.load(open('info.json')); sys.exit(0 if ($2) else 1)" 2> /dev/null; then
        echo "[ERROR] $1: info.json fails '$2'"
        [ -n "$DEBUG" ] && cat info.json
        ERROR=1
    fi
}

# a 1000 x 800 um die with a closed seal ring 32.2 um inside on all sides, as the IHP seal ring PCell draws it,
# and the variants the command has to refuse
python3 - <<'EOF'
import klayout.db as db

def chip(path, die=(0, 0, 1000, 800), seal=(32.2, 32.2, 32.2, 32.2), tops=1, corners=False, extra=None):
    ly = db.Layout()
    ly.dbu = 0.001
    top = ly.create_cell("chip_top")
    w, h = 1000.0, 800.0
    if die:
        top.shapes(ly.layer(189, 4)).insert(db.DBox(*die))
    if corners:
        for x, y in ((40, 40), (952, 752)):
            top.shapes(ly.layer(39, 0)).insert(db.DBox(x, y, x + 8, y + 8))
    elif seal:
        left, bottom, right, top_ = seal
        outer = db.DBox(left, bottom, w - right, h - top_)
        ring = db.Region(outer.to_itype(ly.dbu)) - db.Region(outer.enlarged(-5, -5).to_itype(ly.dbu))
        top.shapes(ly.layer(39, 0)).insert(ring)
    top.shapes(ly.layer(8, 0)).insert(db.DBox(100, 100, 200, 200))
    if extra:
        top.shapes(ly.layer(8, 0)).insert(db.DBox(*extra))
    for i in range(1, tops):
        ly.create_cell(f"spare{i}").shapes(ly.layer(8, 0)).insert(db.DBox(0, 0, 1, 1))
    ly.write(path)

chip("good.gds")
chip("good.gds.gz")
chip("nodie.gds", die=None)
chip("noseal.gds", seal=None)
chip("moved.gds", seal=(30.0, 32.2, 34.4, 32.2))
chip("small.gds", seal=(300.0, 300.0, 300.0, 300.0))
chip("near.gds", seal=(32.21, 32.21, 32.21, 32.21))
chip("outside.gds", seal=(-2.0, -2.0, -2.0, -2.0))
chip("corners.gds", corners=True)
chip("macro.gds", die=(100, 100, 300, 300))
chip("beyond.gds", extra=(990, 790, 1010, 810))
chip("twotops.gds", tops=2)
chip("close.gds", seal=(20.0, 20.0, 20.0, 20.0))

# EdgeSeal shapes that only look closed: a gap with a donut, bars that touch at corners, a plate with a pinhole
def edge_seal(path, region):
    ly = db.Layout()
    ly.dbu = 0.001
    top = ly.create_cell("chip_top")
    top.shapes(ly.layer(189, 4)).insert(db.DBox(0, 0, 1000, 800))
    top.shapes(ly.layer(39, 0)).insert(region)
    ly.write(path)

def box(x1, y1, x2, y2):
    return db.Region(db.DBox(x1, y1, x2, y2).to_itype(0.001))

ring = box(32.2, 32.2, 967.8, 767.8) - box(37.2, 37.2, 962.8, 762.8)
edge_seal("gap_donut.gds", ring - box(32.2, 300, 37.2, 400) + (box(480, 20, 520, 37.2) - box(490, 25, 510, 30)))
edge_seal("kiss.gds", box(37.2, 32.2, 962.8, 37.2) + box(37.2, 762.8, 962.8, 767.8)
          + box(32.2, 37.2, 37.2, 762.8) + box(962.8, 37.2, 967.8, 762.8))
edge_seal("plate.gds", box(32.2, 32.2, 967.8, 767.8) - box(499.5, 399.5, 500.5, 400.5))
# a gap closed only by a 2 nm neck counts as open, an island and a small ring inside a closed ring are no gap
edge_seal("neck.gds", ring - box(32.2, 300, 37.2, 400) + box(34.7, 300, 34.702, 400))
edge_seal("island.gds", ring + box(200, 200, 210, 210) + (box(60, 60, 90, 90) - box(65, 65, 85, 85)))
# chamfered corners, as the PCell draws them, leave pieces outside the ring in its bounding box
def octagon(x1, y1, x2, y2, c):
    return db.Region(db.DPolygon([db.DPoint(x1 + c, y1), db.DPoint(x2 - c, y1), db.DPoint(x2, y1 + c), db.DPoint(x2, y2 - c),
                                  db.DPoint(x2 - c, y2), db.DPoint(x1 + c, y2), db.DPoint(x1, y2 - c), db.DPoint(x1, y1 + c)]).to_itype(0.001))
edge_seal("octagon.gds", octagon(32.2, 32.2, 967.8, 767.8, 20) - octagon(37.2, 37.2, 962.8, 762.8, 18))
EOF

check "chip" 0 "die 1000.0 x 800.0 um, closed seal ring 32.2 um inside" "${ARGS[@]}" good.gds
field "die" "j['sealring_x'] == 1000.0 and j['sealring_y'] == 800.0"
field "top cell" "j['top_cell_name'] == 'chip_top'"
field "PDK" "j['pdk_version'] == '$COMMIT' and j['dependencies']['IHP-Open-PDK'] == '$COMMIT' and j['process'] == 'SG13G2'"
field "fields" "j['name'] == 'chip1' and j['unique_id'] == '1234' and j['design_type'] == 'M' and j['technology'] == 'IHP' and j['license'] == 'Apache-2.0'"
field "tools" "j['tools']['container'] == 'IIC-OSIC-TOOLS 2099.01' and j['tools']['klayout']"
field "release" "j['release'] == {'gds': 'release/v.1.0.0/gds/chip1.gds.gz'}"
field "optional fields left out" "'trl' not in j"

check "gzipped GDS, optional fields" 0 "Written info.json" "${ARGS[@]}" --trl 3 --release-version v.1.0.0 \
    --release-netlist release/chip1.cdl --dependency libraries=sg13g2_stdcell --tool librelane=3.1.0 good.gds.gz
field "optional fields" "j['trl'] == 3 and j['dependencies']['libraries'] == 'sg13g2_stdcell' and j['tools']['librelane'] == '3.1.0'"
field "release block" "j['release'] == {'version': 'v.1.0.0', 'gds': 'release/v.1.0.0/gds/chip1.gds.gz', 'netlist': 'release/chip1.cdl'}"

PDK=ihp-sg13cmos5l check "SG13CMOS5L" 0 "Written info.json" "${ARGS[@]}" good.gds
field "process" "j['process'] == 'SG13CMOS5L'"
PDK=sky130A check "not an IHP PDK" 3 "not an IHP PDK" "${ARGS[@]}" good.gds
check "PDK commit given" 0 "Written info.json" "${ARGS[@]}" --pdk-commit abcdef1 good.gds
field "given commit" "j['pdk_version'] == 'abcdef1'"
check "malformed PDK commit" 2 "is no git commit" "${ARGS[@]}" --pdk-commit xyz good.gds
PDK_ROOT=/nonexistent check "no PDK commit" 2 "give --pdk-commit" "${ARGS[@]}" good.gds

rm -f info.json
check "no prBoundary" 1 "has no prBoundary" "${ARGS[@]}" nodie.gds
check "prBoundary of a macro, not the die" 1 "reach beyond its prBoundary" "${ARGS[@]}" macro.gds
check "shape beyond the die" 1 "reach beyond its prBoundary" "${ARGS[@]}" beyond.gds
check "no seal ring" 1 "has no seal ring" "${ARGS[@]}" noseal.gds
check "open seal ring" 1 "is not closed" "${ARGS[@]}" corners.gds
check "seal ring off center" 1 "30.0, 32.2, 34.4 and 32.2 um" "${ARGS[@]}" moved.gds
check "seal ring too far in" 1 "300.0, 300.0, 300.0 and 300.0 um" "${ARGS[@]}" small.gds
check "seal ring 10 nm off" 1 "32.21, 32.21, 32.21 and 32.21 um" "${ARGS[@]}" near.gds
check "seal ring outside the die" 1 "reach beyond its prBoundary" "${ARGS[@]}" outside.gds
check "seal ring too close to the edge" 1 "20.0, 20.0, 20.0 and 20.0 um" "${ARGS[@]}" close.gds
check "ring with a gap and a donut" 1 "is not closed" "${ARGS[@]}" gap_donut.gds
check "ring of bars that touch at corners" 1 "is not closed" "${ARGS[@]}" kiss.gds
check "plate with a pinhole" 1 "is not closed" "${ARGS[@]}" plate.gds
check "gap closed by a 2 nm neck" 1 "is not closed" "${ARGS[@]}" neck.gds
check "island inside a closed ring" 0 "closed seal ring 32.2 um inside" "${ARGS[@]}" -o - island.gds
check "ring with chamfered corners" 0 "closed seal ring 32.2 um inside" "${ARGS[@]}" -o - octagon.gds
if [ -e info.json ]; then
    echo "[ERROR] a refused layout wrote info.json"
    ERROR=1
fi
check "two top cells" 2 "has 2 top cells" "${ARGS[@]}" twotops.gds
check "top cell selected" 0 "top cell 'chip_top'" "${ARGS[@]}" -c chip_top twotops.gds
check "missing GDS" 2 "[ERROR]" "${ARGS[@]}" missing.gds
check "output folder missing" 2 "cannot write" "${ARGS[@]}" -o nodir/info.json good.gds
check "output is a folder" 2 "cannot write" "${ARGS[@]}" -o pdks good.gds
check "standard output" 0 '"top_cell_name": "chip_top"' "${ARGS[@]}" -o - good.gds

check "no unique ID" 3 "--unique-id" --name chip1 --design-type M --license Apache-2.0 \
    --repository https://github.com/example/chip1 --release-gds chip1.gds.gz good.gds
check "no released GDS" 3 "--release-gds" --name chip1 --unique-id 1234 --design-type M --license Apache-2.0 \
    --repository https://github.com/example/chip1 good.gds
check "empty name" 3 "--name is empty" "${ARGS[@]}" --name " " good.gds
check "placeholder name" 3 "looks like a placeholder" "${ARGS[@]}" --name "<name>" good.gds
check "placeholder license" 3 "looks like a placeholder" "${ARGS[@]}" --license TODO good.gds
check "no URL" 3 "needs a URL" "${ARGS[@]}" --repository example good.gds
check "URL with credentials" 3 "without credentials" "${ARGS[@]}" --repository https://user:token@github.com/example/chip1 good.gds
check "design type" 3 "--design-type" "${ARGS[@]}" --design-type X good.gds
check "TRL out of range" 3 "--trl" "${ARGS[@]}" --trl 12 good.gds
check "KEY=VALUE" 3 "needs KEY=VALUE" "${ARGS[@]}" --tool librelane good.gds
check "placeholder repository" 3 "looks like a placeholder" "${ARGS[@]}" --repository 'https://github.com/<owner>/<repo>' good.gds
check "placeholder tool" 3 "looks like a placeholder" "${ARGS[@]}" --tool 'flow=<version>' good.gds
check "placeholder dependency" 3 "looks like a placeholder" "${ARGS[@]}" --dependency libs=TODO good.gds

if [ $ERROR -eq 0 ]; then
    echo "[INFO] Test sak-ihp-info-json.py passed."
    rm -rf "$WORKDIR"
fi

exit $ERROR
