#!/bin/sh
# ========================================================================
# SPICE-to-SVG conversion script (SPICE, CDL, Spectre) using netlistsvg
#
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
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
# Usage: sak-spice2svg.sh <netlist> <output.svg> [<subcircuit>] [-- <netlistsvg options>]
#
# Draws the netlist like in an analog textbook: supplies at the top, ground at the
# bottom, matched devices mirrored around an axis. Without <subcircuit> it draws the
# top level, or the last subcircuit that no other one uses.
#
# Options after -- go to netlistsvg, such as --flatten all, which draws the devices of
# the subcircuits, --no-values, --no-dummies, or --label vb1,vb2.
#
# This script uses netlistsvg (https://github.com/iic-jku/netlistsvg).
# ========================================================================

ERR_NO_PARAM=1
ERR_CMD_NOT_FOUND=2
ERR_FILE_NOT_FOUND=3
ERR_WRONG_TYPE=4
ERR_CONVERSION=5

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
	echo "SPICE-to-SVG conversion script using netlistsvg (ICD@JKU)"
	echo
	echo "Usage: $0 <netlist> <output.svg> [<subcircuit>] [-- <netlistsvg options>]"
	echo "       The netlist is SPICE, CDL or Spectre."
	echo "       netlistsvg --help lists its options, such as --flatten all or --no-values"
	echo
	exit $ERR_NO_PARAM
fi

if [ ! -x "$(command -v netlistsvg)" ]; then
	echo "[ERROR] netlistsvg could not be found!"
	exit $ERR_CMD_NOT_FOUND
fi

if [ ! -f "$INPUT" ]; then
	echo "[ERROR] File $INPUT not found!"
	exit $ERR_FILE_NOT_FOUND
fi

case "$INPUT" in
	*.json|*.v|*.sv|*.vhd|*.vhdl)
		echo "[ERROR] $INPUT is not a SPICE or Spectre netlist, use sak-v2svg.sh for HDL code!"
		exit $ERR_WRONG_TYPE
		;;
esac

WORK=$(mktemp -d) || exit $ERR_CONVERSION
trap 'rm -rf "$WORK"' EXIT

[ -n "$TOP" ] && set -- --top "$TOP" "$@"
echo "[INFO] Reading $INPUT"
if ! netlistsvg "$INPUT" -o "$WORK/out.svg" "$@" > "$WORK/netlistsvg.log" 2>&1 || [ ! -s "$WORK/out.svg" ]; then
	cat "$WORK/netlistsvg.log"
	echo "[ERROR] netlistsvg could not draw $INPUT!"
	exit $ERR_CONVERSION
fi
# Skipped lines and devices that are not drawn
sed 's/^netlistsvg:/[WARNING]/' "$WORK/netlistsvg.log"

if ! cp "$WORK/out.svg" "$OUTPUT"; then
	echo "[ERROR] Could not write $OUTPUT!"
	exit $ERR_CONVERSION
fi
echo "[DONE] Schematic written to $OUTPUT"
