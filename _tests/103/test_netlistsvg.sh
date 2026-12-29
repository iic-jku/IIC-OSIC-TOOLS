#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the drawings of netlistsvg: check_drawing.py follows the wires by their
# coordinates and compares the connected pins with the netlist, for a design with
# constructs that upstream netlistsvg draws wrong. The symbols of the flip-flops have
# to show the falling clock edge and the active-low reset.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/103
DEBUG=${DEBUG:-0}
ERROR=0

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

yosys -q -p "read_verilog $DIR/design.v; hierarchy -top design; proc; opt; write_json rtl.json" > yosys_rtl.log 2>&1 || fail "yosys cannot write the RTL netlist."
yosys -q -p "read_verilog $DIR/design.v; synth -top design; write_json gates.json" > yosys_gates.log 2>&1 || fail "yosys cannot write the gate-level netlist."
# Upstream netlistsvg runs out of stack with wide buses
echo "module wide (input [159:0] a, b, output [159:0] y, z); genvar i; generate for (i = 0; i < 160; i = i + 1) begin assign y[i] = a[i] ^ b[i]; assign z[i] = a[i] & b[159-i]; end endgenerate endmodule" > wide.v
yosys -q -p "read_verilog wide.v; hierarchy -top wide; proc; opt; write_json wide.json" > yosys_wide.log 2>&1 || fail "yosys cannot write the netlist with wide buses."

# Two inputs that share a bit (nturley/netlistsvg issue #110), with names that are wider than their symbols
echo '{"modules": {"shared": {"attributes": {"top": 1}, "cells": {}, "ports": {
    "a_long_name_of_a_single_input": {"direction": "input", "bits": [2]},
    "a_long_name_of_an_input_bus": {"direction": "input", "bits": [2, 3]},
    "a_long_name_of_an_output": {"direction": "output", "bits": [2]}}}}}' > shared.json

for NETLIST in rtl gates wide shared; do
    # The check needs a wire at every pin, also from the constants
    netlistsvg $NETLIST.json --no-fuse -o $NETLIST.svg > $NETLIST.log 2>&1
    if [ ! -s $NETLIST.svg ]; then
        fail "netlistsvg cannot draw $NETLIST.json: $(tail -n 1 $NETLIST.log)"
        continue
    fi
    python3 "$DIR/check_drawing.py" $NETLIST.json $NETLIST.svg > check_$NETLIST.log 2>&1 || {
        fail "The drawing of $NETLIST.json differs from the netlist."
        head -n 5 check_$NETLIST.log
    }
    [ $NETLIST = wide ] || [ $NETLIST = shared ] && continue
    python3 - $NETLIST.svg << 'EOF' || fail "The drawing of $NETLIST.json lacks a polarity."
import sys
import xml.etree.ElementTree as ET

SVG = "{http://www.w3.org/2000/svg}"
PID = "{https://github.com/nturley/netlistsvg}pid"
inverted = {pin.get(PID) for cell in ET.parse(sys.argv[1]).getroot().findall(SVG + "g")
            for pin in cell.findall(SVG + "g") if pin.find(SVG + "circle") is not None}
clock, reset = ("CLK", "ARST") if sys.argv[1].startswith("rtl") else ("C", "R")
if inverted != {clock, reset}:
    sys.exit(f"[ERROR] Inverted pins: {sorted(inverted)}")
EOF
done

# By default an operator with a constant is one symbol
netlistsvg rtl.json -o fused.svg > fused.log 2>&1
grep -q ">+ 3<" fused.svg || fail "The adder is not drawn together with its constant."

python3 - shared.svg << 'EOF' || fail "The drawing of shared.json cuts off a name."
import re
import sys
import xml.etree.ElementTree as ET

SVG = "{http://www.w3.org/2000/svg}"
root = ET.parse(sys.argv[1]).getroot()
names = 0
for cell in root.findall(SVG + "g"):
    left = float(re.match(r"translate\(([-\d.]+)", cell.get("transform", "translate(0")).group(1))
    for text in cell.findall(SVG + "text"):
        if (text.text or "").startswith("a_long_name"):
            # The names are centered and about 6 px wide per character
            names += 1
            center, half = left + float(text.get("x")), 3 * len(text.text)
            if center < half or center + half > float(root.get("width")):
                sys.exit(f"[ERROR] {text.text} is outside of the drawing")
if names != 3:
    sys.exit(f"[ERROR] {names} of 3 names found")
EOF

if [ "$DEBUG" = 1 ]; then
    cat ./*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <netlistsvg> FAILED."
    exit 1
else
    echo "[INFO] Test <netlistsvg> passed."
    exit 0
fi
