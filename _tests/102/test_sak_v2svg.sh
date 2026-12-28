#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test sak-v2svg.sh, which draws HDL code with Yosys and netlistsvg: a Verilog, a
# SystemVerilog and a VHDL design with a module below the top one, the choice of
# the top module, and wrong input.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/102
DEBUG=${DEBUG:-0}
ERROR=0

mkdir -p "$WORKDIR/in dir"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# allow testing a not-yet-installed script version
V2SVG=${SAK_V2SVG:-sak-v2svg.sh}

# A path with a space, and a file included from the directory of the input
cp "$DIR"/cnt.* "in dir/"
echo '`define STEP 4'"'"'d1' > "in dir/step.vh"

for EXT in v sv vhd; do
    if ! "$V2SVG" "in dir/cnt.$EXT" "$EXT.svg" > "$EXT.log" 2>&1; then
        fail "sak-v2svg.sh cannot draw cnt.$EXT: $(tail -n 1 "$EXT.log")"
        continue
    fi
    # The ports, the adder and the box of the module below the top one
    python3 - "$EXT.svg" << 'EOF' || fail "The schematic of cnt.$EXT is incomplete."
import sys
import xml.etree.ElementTree as ET

root = ET.parse(sys.argv[1]).getroot()
types = [e.get("{https://github.com/nturley/netlistsvg}type") for e in root.iter()]
texts = {(e.text or "").strip() for e in root.iter() if e.tag.endswith("text")}
missing = [t for t in ("inputExt", "outputExt", "add") if t not in types]
missing += [p for p in ("clk", "rst", "q", "n") if p not in texts]
if not any(t.startswith("inv") for t in texts):
    missing.append("inv")
if missing:
    sys.exit(f"[ERROR] Missing: {missing}, found {sorted(filter(None, types))} and {sorted(texts)}")
EOF

    # Another top module: only the inverter, without the clock
    "$V2SVG" "in dir/cnt.$EXT" "$EXT.inv.svg" inv > "$EXT.inv.log" 2>&1 || fail "sak-v2svg.sh cannot draw inv of cnt.$EXT: $(tail -n 1 "$EXT.inv.log")"
    if ! grep -q ">a<" "$EXT.inv.svg" || grep -q ">clk<" "$EXT.inv.svg"; then
        fail "The top module inv of cnt.$EXT was not drawn."
    fi

    echo "module entity broken (" > "bad.$EXT"
    "$V2SVG" "bad.$EXT" bad.svg > "bad_$EXT.log" 2>&1 && fail "sak-v2svg.sh accepts a broken .$EXT file."
done
"$V2SVG" missing.v bad.svg > missing.log 2>&1 && fail "sak-v2svg.sh accepts a missing file."
"$V2SVG" v.svg bad.svg > type.log 2>&1 && fail "sak-v2svg.sh accepts a file that is no HDL code."
[ -e bad.svg ] && fail "sak-v2svg.sh writes a file for a wrong input."

if [ "$DEBUG" = 1 ]; then
    cat ./*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-v2svg> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-v2svg> passed."
    exit 0
fi
