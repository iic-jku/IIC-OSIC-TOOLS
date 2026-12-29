#!/bin/sh
# ========================================================================
# HDL-to-SVG conversion script (Verilog, SystemVerilog, VHDL) using Yosys and netlistsvg
#
# SPDX-FileCopyrightText: 2022-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# SPDX-License-Identifier: Apache-2.0
#
# Usage: sak-v2svg.sh [-r] <input.v|.sv|.vhd> <output.svg> [<top>] [-- <netlistsvg options>]
#
# Draws the top module, with the modules below it as boxes. Without <top>,
# Yosys looks for the top module.
#
# The netlist is simplified for the drawing: unused bits and don't-care values
# are removed, and the ports of a memory are collected in one box. With -r
# (raw), only processes are converted and the basic cleanup is done.
#
# Options after -- go to netlistsvg, such as --expand all, which draws the modules
# inside of their boxes, or --hide clk,rst_n.
#
# This script uses Yosys (https://github.com/YosysHQ/yosys) with its slang and
# ghdl plugins, and netlistsvg (https://github.com/iic-jku/netlistsvg).
# ========================================================================

ERR_NO_PARAM=1
ERR_CMD_NOT_FOUND=2
ERR_FILE_NOT_FOUND=3
ERR_WRONG_TYPE=4
ERR_CONVERSION=5

SIMPLIFY="opt -undriven; wreduce; peepopt; opt_clean; memory_collect; opt -mux_undef; clean;"
if [ "$1" = "-r" ]; then
	SIMPLIFY=""
	shift
fi

# The arguments before -- are for this script, the others stay in "$@"
INPUT=""
OUTPUT=""
TOP=""
COUNT=0
while [ $# -gt 0 ] && [ "$1" != "--" ]; do
	COUNT=$((COUNT + 1))
	case $COUNT in
		1) INPUT=$1 ;;
		2) OUTPUT=$1 ;;
		3) TOP=$1 ;;
	esac
	shift
done
[ $# -gt 0 ] && shift

if [ $COUNT -lt 2 ] || [ $COUNT -gt 3 ]; then
	echo
	echo "HDL-to-SVG conversion script using Yosys and netlistsvg (ICD@JKU)"
	echo
	echo "Usage: $0 [-r] <input.v|.sv|.vhd> <output.svg> [<top>] [-- <netlistsvg options>]"
	echo "       -r  draw the netlist as read, without simplifying it"
	echo "       netlistsvg --help lists its options, such as --expand all or --hide clk,rst_n"
	echo
	exit $ERR_NO_PARAM
fi

for CMD in yosys netlistsvg; do
	if [ ! -x "$(command -v $CMD)" ]; then
		echo "[ERROR] $CMD could not be found!"
		exit $ERR_CMD_NOT_FOUND
	fi
done

if [ ! -f "$INPUT" ]; then
	echo "[ERROR] File $INPUT not found!"
	exit $ERR_FILE_NOT_FOUND
fi

WORK=$(mktemp -d) || exit $ERR_CONVERSION
trap 'rm -rf "$WORK"' EXIT

# The Yosys commands do not all accept a path with spaces, so they get a link.
# Files included by the input are searched next to it.
DIR=$(cd "$(dirname "$INPUT")" && pwd)
ln -s "$DIR" "$WORK/dir"
case "${INPUT##*.}" in
	v|V)
		ln -s "$DIR/$(basename "$INPUT")" "$WORK/in.v"
		READ="read_verilog -I$WORK/dir $WORK/in.v"
		;;
	sv|SV)
		# slang knows more of SystemVerilog than read_verilog -sv
		ln -s "$DIR/$(basename "$INPUT")" "$WORK/in.sv"
		READ="read_slang --best-effort-hierarchy --allow-toplevel-iface-ports -I $WORK/dir ${TOP:+--top $TOP} $WORK/in.sv"
		;;
	vhd|vhdl|VHD|VHDL)
		ln -s "$DIR/$(basename "$INPUT")" "$WORK/in.vhd"
		READ="ghdl --std=08 --workdir=$WORK $WORK/in.vhd -e $TOP"
		# ghdl names the top module in lower case
		TOP=$(echo "$TOP" | tr '[:upper:]' '[:lower:]')
		;;
	*)
		echo "[ERROR] $INPUT is neither Verilog (.v), SystemVerilog (.sv) nor VHDL (.vhd, .vhdl)!"
		exit $ERR_WRONG_TYPE
		;;
esac

if [ -n "$TOP" ]; then
	HIER="-top $TOP"
else
	HIER="-auto-top"
fi

# opt is optional, makes nicer looking schematic
echo "[INFO] Reading $INPUT"
if ! yosys -q -p "$READ; hierarchy $HIER; proc; opt; $SIMPLIFY write_json $WORK/out.json" > "$WORK/yosys.log" 2>&1; then
	cat "$WORK/yosys.log"
	echo "[ERROR] Yosys could not read $INPUT!"
	exit $ERR_CONVERSION
fi

# Draws the netlist within $1 seconds (0: no limit), with the other arguments as options
draw() {
	LIMIT=$1
	shift
	rm -f "$WORK/out.svg"
	timeout "$LIMIT" netlistsvg "$WORK/out.json" -o "$WORK/out.svg" "$@" > "$WORK/netlistsvg.log" 2>&1 && [ -s "$WORK/out.svg" ]
}

# The network simplex layout has fewer crossings and shorter wires than the default
# one, but it gets slow and then runs out of stack on large or deep netlists. Then the
# default layout is used.
MAX_CELLS=300
MAX_SECONDS=15
CELLS=$(python3 -c '
import json, sys
modules = json.load(open(sys.argv[1]))["modules"].values()
top = [m for m in modules if int(m.get("attributes", {}).get("top", "0"), 2)]
print(len(top[0]["cells"]))' "$WORK/out.json" 2> /dev/null || echo $((MAX_CELLS + 1)))
DONE=0
if [ "$CELLS" -le $MAX_CELLS ]; then
	draw $MAX_SECONDS --elk layered.layering.strategy=NETWORK_SIMPLEX --elk layered.nodePlacement.strategy=NETWORK_SIMPLEX \
		--elk layered.thoroughness=30 "$@" && DONE=1
fi
if [ $DONE -eq 0 ] && ! draw 0 "$@"; then
	cat "$WORK/netlistsvg.log"
	echo "[ERROR] netlistsvg could not draw $INPUT!"
	exit $ERR_CONVERSION
fi

if ! cp "$WORK/out.svg" "$OUTPUT"; then
	echo "[ERROR] Could not write $OUTPUT!"
	exit $ERR_CONVERSION
fi
echo "[DONE] Schematic written to $OUTPUT"
