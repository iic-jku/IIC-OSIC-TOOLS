#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test sak-net2svg.py and netlistsvg, which draw HDL code and netlists as schematics.
# check_drawing.py (digital) and check_analog.py follow the wires by their coordinates
# and compare the connected pins with the netlist. The three parts run in parallel,
# each in its own directory.
# shellcheck disable=SC2329 # the parts are called by name

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/102
DEBUG=${DEBUG:-0}
ERROR=0

# allow testing a not-yet-installed script version
NET2SVG=${SAK_NET2SVG:-sak-net2svg.py}

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# HDL code: a Verilog, a SystemVerilog and a VHDL design with a module below the top
# one, the choice of the top module, the simplified and the raw netlist, a large one,
# the options, and wrong input
test_hdl() {
    # A path with a space, and a file included from the directory of the input
    mkdir "in dir"
    cp "$DIR"/cnt.* "in dir/"
    echo '`define STEP 4'"'"'d1' > "in dir/step.vh"

    for EXT in v sv vhd; do
        if ! "$NET2SVG" "in dir/cnt.$EXT" "$EXT.svg" > "$EXT.log" 2>&1; then
            fail "sak-net2svg.py cannot draw cnt.$EXT: $(tail -n 1 "$EXT.log")"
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
        "$NET2SVG" "in dir/cnt.$EXT" "$EXT.inv.svg" inv > "$EXT.inv.log" 2>&1 || fail "sak-net2svg.py cannot draw inv of cnt.$EXT: $(tail -n 1 "$EXT.inv.log")"
        if ! grep -q ">a<" "$EXT.inv.svg" || grep -q ">clk<" "$EXT.inv.svg"; then
            fail "The top module inv of cnt.$EXT was not drawn."
        fi

        echo "module entity broken (" > "bad.$EXT"
        "$NET2SVG" "bad.$EXT" bad.svg > "bad_$EXT.log" 2>&1 && fail "sak-net2svg.py accepts a broken .$EXT file."
    done

    # The netlist is simplified, but not with -r: the adder has 32 bits then
    echo "module wide (input clk, output reg [3:0] q); always @(posedge clk) q <= q + 1; endmodule" > wide.v
    "$NET2SVG" wide.v wide.svg > wide.log 2>&1 || fail "sak-net2svg.py cannot draw wide.v."
    "$NET2SVG" -r wide.v raw.svg > raw.log 2>&1 || fail "sak-net2svg.py -r cannot draw wide.v."
    grep -q "/32/" wide.svg && fail "The netlist of wide.v is not simplified."
    grep -q "/32/" raw.svg || fail "The netlist of wide.v is simplified with -r."

    # Options after -- go to netlistsvg
    "$NET2SVG" "in dir/cnt.v" expand.svg -- --expand all --hide clk > expand.log 2>&1 || fail "sak-net2svg.py does not accept options of netlistsvg."
    if ! grep -q ">a<" expand.svg || grep -q ">clk<" expand.svg; then
        fail "sak-net2svg.py does not pass the options to netlistsvg."
    fi

    # The better layout is only for small netlists. A large one gets the default layout at
    # once, a deep one after the better layout ran out of stack or time.
    echo "module large (input clk, a, output q); reg [319:0] s; genvar i; generate for (i = 1; i < 320; i = i + 1) always @(posedge clk) s[i] <= ~s[i-1]; endgenerate always @(posedge clk) s[0] <= a; assign q = s[319]; endmodule" > large.v
    echo "module deep (input clk, input [15:0] a, b, output reg [31:0] y); integer i; reg [31:0] s; always @(posedge clk) begin s = 0; for (i = 1; i < 40; i = i + 1) s = (s ^ (a * i)) + b; y <= s; end endmodule" > deep.v
    for NAME in large deep; do
        "$NET2SVG" "$NAME.v" "$NAME.svg" > "$NAME.log" 2>&1 &
    done
    wait
    for NAME in large deep; do
        [ -s "$NAME.svg" ] || fail "sak-net2svg.py cannot draw a $NAME netlist: $(tail -n 1 "$NAME.log")"
    done

    # Another file extension, the JSON netlist of Yosys, and the former name of the script
    cp wide.v wide.txt
    "$NET2SVG" wide.txt bad.svg > type_none.log 2>&1 && fail "sak-net2svg.py reads Verilog code as a SPICE netlist."
    "$NET2SVG" --type verilog wide.txt type.svg > type_v.log 2>&1 || fail "sak-net2svg.py does not accept --type."
    cmp -s type.svg wide.svg || fail "--type verilog draws another schematic than the extension .v."
    cp wide.v in.v
    yosys -q -p "read_verilog in.v; hierarchy -auto-top; proc; opt; write_json wide.json" > json.log 2>&1
    "$NET2SVG" wide.json json.svg wide >> json.log 2>&1 || fail "sak-net2svg.py cannot draw a netlist of Yosys."
    cmp -s json.svg raw.svg || fail "The netlist of Yosys is drawn differently than with -r."
    ALIAS="$(dirname "$(command -v "$NET2SVG")")/sak-v2svg.sh"
    "$ALIAS" wide.v alias.svg > alias.log 2>&1 || fail "The alias sak-v2svg.sh does not work."
    cmp -s alias.svg wide.svg || fail "The alias sak-v2svg.sh draws another schematic."

    "$NET2SVG" missing.v bad.svg > missing.log 2>&1 && fail "sak-net2svg.py accepts a missing file."
    "$NET2SVG" v.svg bad.svg > type.log 2>&1 && fail "sak-net2svg.py accepts a file that is neither HDL code nor a netlist."
    [ -e bad.svg ] && fail "sak-net2svg.py writes a file for a wrong input."
}

# The connections in digital drawings, for a design with constructs that upstream
# netlistsvg draws wrong. The symbols of the flip-flops have to show the falling clock
# edge and the active-low reset.
test_digital() {
    yosys -q -p "read_verilog $DIR/design.v; hierarchy -top design; proc; opt; write_json rtl.json" > yosys_rtl.log 2>&1 || fail "yosys cannot write the RTL netlist."
    yosys -q -p "read_verilog $DIR/design.v; synth -top design; write_json gates.json" > yosys_gates.log 2>&1 || fail "yosys cannot write the gate-level netlist."
    # Upstream netlistsvg runs out of stack with wide buses
    echo "module wide (input [159:0] a, b, output [159:0] y, z); genvar i; generate for (i = 0; i < 160; i = i + 1) begin assign y[i] = a[i] ^ b[i]; assign z[i] = a[i] & b[159-i]; end endgenerate endmodule" > wide.v
    yosys -q -p "read_verilog wide.v; hierarchy -top wide; proc; opt; write_json wide.json" > yosys_wide.log 2>&1 || fail "yosys cannot write the netlist with wide buses."

    # Constants at inout pins, also next to signals (issue #621)
    echo "(* blackbox *) module blk (inout a, b, inout [3:0] c, input d, output q); endmodule module tied (inout [1:0] w, output y); blk u (.a(1'b0), .b(1'b0), .c({2'b10, w}), .d(1'b1), .q(y)); endmodule" > tied.v
    yosys -q -p "read_verilog tied.v; hierarchy -top tied; proc; opt; write_json tied.json" > yosys_tied.log 2>&1 || fail "yosys cannot write the netlist with constants at inout pins."

    # Two inputs that share a bit (nturley/netlistsvg issue #110), with names that are wider than their symbols
    echo '{"modules": {"shared": {"attributes": {"top": 1}, "cells": {}, "ports": {
        "a_long_name_of_a_single_input": {"direction": "input", "bits": [2]},
        "a_long_name_of_an_input_bus": {"direction": "input", "bits": [2, 3]},
        "a_long_name_of_an_output": {"direction": "output", "bits": [2]}}}}}' > shared.json

    for NETLIST in rtl gates wide tied shared; do
        # The check needs a wire at every pin, also from the constants
        netlistsvg "$NETLIST.json" --no-fuse -o "$NETLIST.svg" > "$NETLIST.log" 2>&1
        if [ ! -s "$NETLIST.svg" ]; then
            fail "netlistsvg cannot draw $NETLIST.json: $(tail -n 1 "$NETLIST.log")"
            continue
        fi
        python3 "$DIR/check_drawing.py" "$NETLIST.json" "$NETLIST.svg" > "check_$NETLIST.log" 2>&1 || {
            fail "The drawing of $NETLIST.json differs from the netlist."
            head -n 5 "check_$NETLIST.log"
        }
        [ "$NETLIST" = wide ] || [ "$NETLIST" = tied ] || [ "$NETLIST" = shared ] && continue
        python3 - "$NETLIST.svg" << 'EOF' || fail "The drawing of $NETLIST.json lacks a polarity."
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
}

# The connections in analog drawings of SPICE, CDL and Spectre netlists, the options,
# and wrong input
test_analog() {
    for CASE in "ota.spice ota" "ota.spice vco" "bandgap.cdl bandgap" "gilbert.scs gilbert"; do
        read -r NETLIST NAME <<< "$CASE"
        if ! "$NET2SVG" "$DIR/$NETLIST" "$NAME.svg" "$NAME" > "$NAME.log" 2>&1; then
            fail "sak-net2svg.py cannot draw $NAME: $(tail -n 1 "$NAME.log")"
            continue
        fi
        python3 "$DIR/check_analog.py" "$DIR/$NETLIST" "$NAME.svg" "$NAME" > "check_$NAME.log" 2>&1 || {
            fail "The drawing of $NAME differs from the netlist."
            head -n 5 "check_$NAME.log"
        }
    done
    grep -q ">10/1<" ota.svg || fail "The drawing has no transistor sizes."

    # The check itself finds a difference
    sed 's/^XM4 out x /XM4 out inn /' "$DIR/ota.spice" > other.spice
    python3 "$DIR/check_analog.py" other.spice ota.svg ota > check_other.log 2>&1 && fail "check_analog.py accepts the drawing of another netlist."

    # Options after -- go to netlistsvg
    "$NET2SVG" "$DIR/ota.spice" plain.svg ota -- --no-values > plain.log 2>&1 || fail "sak-net2svg.py does not accept options of netlistsvg."
    grep -q ">10/1<" plain.svg && fail "sak-net2svg.py does not pass the options to netlistsvg."

    # Fingers as extracted by Magic: drain and source of every second one are swapped, and
    # the outer ones have other diffusions. They are one transistor with the source at the rail.
    cat > fingers.spice << 'EOF'
.subckt inv vin vout vdd vss
XM1 vss vin vout vss sg13_lv_nmos l=1u w=1u as=0.19p ps=1.38u ad=0.34p pd=2.68u
XM2 vout vin vss vss sg13_lv_nmos l=1u w=1u as=0.34p ps=2.68u ad=0.19p pd=1.38u
XM3 vout vin vdd vdd sg13_lv_pmos l=1u w=6u as=1.14p ps=6.38u ad=2.04p pd=12.68u
XM4 vdd vin vout vdd sg13_lv_pmos l=1u w=6u as=2.04p ps=12.68u ad=1.14p pd=6.38u
.ends
EOF
    cat > merged.spice << 'EOF'
.subckt inv vin vout vdd vss
XM1 vout vin vss vss sg13_lv_nmos l=1u w=1u
XM3 vout vin vdd vdd sg13_lv_pmos l=1u w=6u
.ends
EOF
    "$NET2SVG" fingers.spice fingers.svg inv > fingers.log 2>&1 || fail "sak-net2svg.py cannot draw fingers.spice."
    python3 "$DIR/check_analog.py" merged.spice fingers.svg inv > check_fingers.log 2>&1 || fail "Fingers with drain and source swapped are not merged."
    grep -q ">1/1 ×2<" fingers.svg && grep -q ">6/1 ×2<" fingers.svg || fail "The merged fingers have no multiplier."

    # PDK devices are subcircuits, without the PDK they are still transistors
    grep -q 'data-kind="pmos"' ota.svg || fail "The transistors of the PDK are not recognized."

    "$NET2SVG" missing.spice bad.svg > missing.log 2>&1 && fail "sak-net2svg.py accepts a missing file."
    "$NET2SVG" "$DIR/ota.spice" bad.svg none > none.log 2>&1 && fail "sak-net2svg.py accepts an unknown subcircuit."
    echo "* nothing" > empty.spice
    "$NET2SVG" empty.spice bad.svg > empty.log 2>&1 && fail "sak-net2svg.py accepts a netlist without devices."
    "$NET2SVG" -r "$DIR/ota.spice" bad.svg ota > raw.log 2>&1 && fail "sak-net2svg.py accepts -r for a SPICE netlist."
    [ -e bad.svg ] && fail "sak-net2svg.py writes a file for a wrong input."
}

declare -A PIDS
for PART in hdl digital analog; do
    mkdir -p "$WORKDIR/$PART"
    (cd "$WORKDIR/$PART" || exit 1; "test_$PART"; exit $ERROR) &
    PIDS[$PART]=$!
done
for PART in "${!PIDS[@]}"; do
    wait "${PIDS[$PART]}" || fail "The $PART part failed."
done

if [ "$DEBUG" = 1 ]; then
    cat "$WORKDIR"/*/*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-net2svg> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-net2svg> passed."
    exit 0
fi
