#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test sak-net2svg.sh, which draws HDL code with Yosys and netlistsvg: a Verilog, a
# SystemVerilog and a VHDL design with a module below the top one, the choice of
# the top module, the simplified and the raw netlist, a large one, and wrong input.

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
NET2SVG=${SAK_NET2SVG:-sak-net2svg.sh}

# A path with a space, and a file included from the directory of the input
cp "$DIR"/cnt.* "in dir/"
echo '`define STEP 4'"'"'d1' > "in dir/step.vh"

for EXT in v sv vhd; do
    if ! "$NET2SVG" "in dir/cnt.$EXT" "$EXT.svg" > "$EXT.log" 2>&1; then
        fail "sak-net2svg.sh cannot draw cnt.$EXT: $(tail -n 1 "$EXT.log")"
        continue
    fi
    # The ports, the adder with its constant and the box of the module below the top one
    python3 - "$EXT.svg" << 'EOF' || fail "The schematic of cnt.$EXT is incomplete."
import sys
import xml.etree.ElementTree as ET

root = ET.parse(sys.argv[1]).getroot()
types = [e.get("{https://github.com/nturley/netlistsvg}type") for e in root.iter()]
texts = {(e.text or "").strip() for e in root.iter() if e.tag.endswith("text")}
missing = [t for t in ("inputExt", "outputExt", "fused") if t not in types]
missing += [p for p in ("clk", "rst", "q", "n", "+ 1") if p not in texts]
if not any(t.startswith("inv") for t in texts):
    missing.append("inv")
if missing:
    sys.exit(f"[ERROR] Missing: {missing}, found {sorted(filter(None, types))} and {sorted(texts)}")
EOF

    # Another top module: only the inverter, without the clock
    "$NET2SVG" "in dir/cnt.$EXT" "$EXT.inv.svg" inv > "$EXT.inv.log" 2>&1 || fail "sak-net2svg.sh cannot draw inv of cnt.$EXT: $(tail -n 1 "$EXT.inv.log")"
    if ! grep -q ">a<" "$EXT.inv.svg" || grep -q ">clk<" "$EXT.inv.svg"; then
        fail "The top module inv of cnt.$EXT was not drawn."
    fi

    echo "module entity broken (" > "bad.$EXT"
    "$NET2SVG" "bad.$EXT" bad.svg > "bad_$EXT.log" 2>&1 && fail "sak-net2svg.sh accepts a broken .$EXT file."
done

# The netlist is simplified, but not with -r: the adder has 32 bits then
echo "module wide (input clk, output reg [3:0] q); always @(posedge clk) q <= q + 1; endmodule" > wide.v
"$NET2SVG" wide.v wide.svg > wide.log 2>&1 || fail "sak-net2svg.sh cannot draw wide.v."
"$NET2SVG" -r wide.v raw.svg > raw.log 2>&1 || fail "sak-net2svg.sh -r cannot draw wide.v."
grep -q "/32/" wide.svg && fail "The netlist of wide.v is not simplified."
grep -q "/32/" raw.svg || fail "The netlist of wide.v is simplified with -r."

# Options after -- go to netlistsvg
"$NET2SVG" "in dir/cnt.v" expand.svg -- --expand all --hide clk > expand.log 2>&1 || fail "sak-net2svg.sh does not accept options of netlistsvg."
if ! grep -q ">a<" expand.svg || grep -q ">clk<" expand.svg; then
    fail "sak-net2svg.sh does not pass the options to netlistsvg."
fi

# The better layout is only for small netlists. A large one gets the default layout at
# once, a deep one after the better layout ran out of stack or time.
echo "module large (input clk, a, output q); reg [319:0] s; genvar i; generate for (i = 1; i < 320; i = i + 1) always @(posedge clk) s[i] <= ~s[i-1]; endgenerate always @(posedge clk) s[0] <= a; assign q = s[319]; endmodule" > large.v
echo "module deep (input clk, input [15:0] a, b, output reg [31:0] y); integer i; reg [31:0] s; always @(posedge clk) begin s = 0; for (i = 1; i < 40; i = i + 1) s = (s ^ (a * i)) + b; y <= s; end endmodule" > deep.v
for NAME in large deep; do
    "$NET2SVG" $NAME.v $NAME.svg > $NAME.log 2>&1 &
done
wait
for NAME in large deep; do
    [ -s $NAME.svg ] || fail "sak-net2svg.sh cannot draw a $NAME netlist: $(tail -n 1 $NAME.log)"
done

# Another file extension, the JSON netlist of Yosys, and the former name of the script
cp wide.v wide.txt
"$NET2SVG" wide.txt bad.svg > type_none.log 2>&1 && fail "sak-net2svg.sh reads Verilog code as a SPICE netlist."
"$NET2SVG" --type verilog wide.txt type.svg > type_v.log 2>&1 || fail "sak-net2svg.sh does not accept --type."
cmp -s type.svg wide.svg || fail "--type verilog draws another schematic than the extension .v."
cp wide.v in.v
yosys -q -p "read_verilog in.v; hierarchy -auto-top; proc; opt; write_json wide.json" > json.log 2>&1
"$NET2SVG" wide.json json.svg wide >> json.log 2>&1 || fail "sak-net2svg.sh cannot draw a netlist of Yosys."
cmp -s json.svg raw.svg || fail "The netlist of Yosys is drawn differently than with -r."
ALIAS="$(dirname "$(command -v "$NET2SVG")")/sak-v2svg.sh"
"$ALIAS" wide.v alias.svg > alias.log 2>&1 || fail "The alias sak-v2svg.sh does not work."
cmp -s alias.svg wide.svg || fail "The alias sak-v2svg.sh draws another schematic."

"$NET2SVG" missing.v bad.svg > missing.log 2>&1 && fail "sak-net2svg.sh accepts a missing file."
"$NET2SVG" v.svg bad.svg > type.log 2>&1 && fail "sak-net2svg.sh accepts a file that is neither HDL code nor a netlist."
[ -e bad.svg ] && fail "sak-net2svg.sh writes a file for a wrong input."

if [ "$DEBUG" = 1 ]; then
    cat ./*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-net2svg-hdl> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-net2svg-hdl> passed."
    exit 0
fi
