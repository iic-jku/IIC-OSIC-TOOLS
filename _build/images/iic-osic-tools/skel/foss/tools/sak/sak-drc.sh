#!/bin/sh
# ========================================================================
# DRC (Design Rule Check) Script for Open-Source IC Design
#
# SPDX-FileCopyrightText: 2021-2027 Harald Pretl and Simon Dorrer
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
# Usage: sak-drc.sh [--json] [-d] [-m|-k|-b|-g|-i] [-c] [-l <level>] [-R] [-s <suite>|-D <decks>] [-j <n>] [-f <pattern>]... [-p] [-w <workdir>] <cellname>
#        -m, --engine magic  Run Magic DRC (default)
#        -k, --engine klayout  Run KLayout DRC
#        -b, --engine magic,klayout  Run Magic and KLayout DRC
#        -g, --engine gdscheck  Run gdscheck DRC
#        -i, --engine davinci  Run DaVinci DRC (ihp-sg13g2 and ihp-sg13cmos5l only)
#        -c, --clean  Clean output files before running
#        -l, --level <level>  KLayout/gdscheck/DaVinci DRC level: precheck|macro|regular (default: macro)
#        -R, --no-recommended  Leave out the recommended rules, which KLayout and DaVinci run on the IHP PDKs at macro and regular (Magic still checks its own)
#        -s, --suite <suite>  gdscheck suite, e.g. density or antenna (default: derived from -l)
#        -D, --decks <decks>  gdscheck rule decks instead of a suite, comma-separated, e.g. activ,gatpoly
#        -j, --jobs <n>  Run at most <n> KLayout processes at once (default: 4, or the CPU count if lower), and gdscheck or DaVinci on <n> CPUs (default: all)
#        -f, --flatten <pattern>  Flatten the GDS subcells matching <pattern> when Magic reads them (e.g. 'via*'), repeat -f for more patterns.
#            A pattern that matches the top cell is refused: Magic would flatten it away and check an empty cell.
#            So is <none>, which Magic reads as clearing the patterns before it.
#        -p, --flatten-pdk  Also flatten the subcells the PDK lists for reading its macros into Magic (libs.tech/magic/read_*_gds.tcl),
#            e.g. the IO cells and the SRAM of the IHP PDKs. Any cell with a matching name is flattened, its errors
#            are still reported in its parent. A listed pattern that matches the top cell is left out.
#        -w, --workdir <workdir>  Use <workdir> to store result files (default: current dir)
#        -d, --debug  Enable debug information
#        --json  Print one JSON object with the result on stdout, all messages go to stderr (see sak-report.py)
#        --help  Print the usage
#        A long option takes its value as --name value or --name=value
# ========================================================================

ERR_DRC=1
ERR_FILE_NOT_FOUND=2
ERR_NO_PARAM=3
ERR_CMD_NOT_FOUND=4
ERR_UNKNOWN_FILE=5
ERR_PDK_NOT_SUPPORTED=6
ERR_NO_OUTPUT=7
ERR_NO_VAR=8

# --json: print one JSON object on stdout and send every other message to stderr
# -------------------------------------------------------------------------------

JSON=0
JSON_DONE=0
JSON_REPORTS=""
# take --json out of the arguments, the others keep their order and quoting
for _arg in "$@"; do
	shift
	if [ "$_arg" = "--json" ]; then
		JSON=1
	else
		set -- "$@" "$_arg"
	fi
done

# a run that ends without a result object (usage, missing input, failed tool) prints the error object with the exit code of the script.
# Its error text is JSON_ERROR if set, else a short reason derived from the exit code (the full message is on stderr).
JSON_ERROR=""
json_error() {
	_rc=$?
	[ "$JSON_DONE" -eq 1 ] && return
	_reason=$JSON_ERROR
	if [ -z "$_reason" ]; then
		case "$_rc" in
			"$ERR_DRC")	_reason="DRC findings" ;;
			"$ERR_FILE_NOT_FOUND")	_reason="layout not found" ;;
			"$ERR_NO_PARAM")	_reason="wrong usage or missing parameter" ;;
			"$ERR_CMD_NOT_FOUND")	_reason="a required tool was not found" ;;
			"$ERR_UNKNOWN_FILE")	_reason="unsupported layout format" ;;
			"$ERR_PDK_NOT_SUPPORTED")	_reason="PDK not supported" ;;
			"$ERR_NO_OUTPUT")	_reason="a DRC run failed or produced no report" ;;
			"$ERR_NO_VAR")	_reason="PDK environment variable not set" ;;
			*)	_reason="sak-drc.sh ended with exit code $_rc" ;;
		esac
	fi
	# JSON string: control characters become spaces, backslash and double quote are escaped
	_reason=$(printf '%s' "$_reason" | tr '\000-\037' ' ' | sed 's/\\/\\\\/g; s/"/\\"/g')
	printf '{"schema": 1, "tool": "sak-drc", "status": "error", "error": "%s", "exit_code": %d, "input": []}\n' "$_reason" "$_rc" >&3
}

if [ "$JSON" -eq 1 ]; then
	exec 3>&1 1>&2
	trap json_error EXIT
fi

# print the result object for the report files collected in JSON_REPORTS (one path per line), compared against the layout <$1> for staleness
json_result() {
	_layout=$1
	_ifs=$IFS
	IFS='
'
	set -f
	# shellcheck disable=SC2086
	set -- $JSON_REPORTS
	IFS=$_ifs
	set +f
	_json=$(sak-report.py --json --tool sak-drc --newer-than "$_layout" "$@")
	_rc=$?
	# 0 and 1 are the verdict of sak-report.py, anything else means it could not read a report (its message is on stderr)
	if [ "$_rc" -gt 1 ] || [ -z "$_json" ]; then
		_msg=$(printf '%s' "$_json" | python3 -c 'import json, sys; print(json.load(sys.stdin)["error"])' 2>/dev/null)
		JSON_ERROR="sak-report.py could not summarize the reports (exit code $_rc)${_msg:+: $_msg}"
		echo "[ERROR] sak-report.py could not summarize the reports!"
		exit $ERR_NO_OUTPUT
	fi
	# the exit code of this script follows its own verdict, so a result that contradicts it is not printed
	_own=1
	[ "$DRC_CLEAN" -eq 1 ] && _own=0
	if [ "$_rc" -ne "$_own" ]; then
		_seen=findings
		[ "$_rc" -eq 0 ] && _seen=clean
		_found=findings
		[ "$_own" -eq 0 ] && _found=clean
		JSON_ERROR="sak-report.py reads the reports as $_seen, but sak-drc.sh found $_found"
		echo "[ERROR] $JSON_ERROR!"
		return
	fi
	printf '%s\n' "$_json" >&3
	JSON_DONE=1
}

usage() {
	echo
	echo "DRC script for Magic, KLayout, gdscheck, and DaVinci (ICD@JKU)"
	echo
	echo "Usage: $0 [--json] [-d] [-m|-k|-b|-g|-i] [-c] [-l <level>] [-R] [-s <suite>|-D <decks>] [-j <n>] [-f <pattern>]... [-p] [-w <workdir>] <cellname>"
	echo
	echo "       -m, --engine magic: Run Magic DRC (default, not for ics55, asap7 and TR-1um, which have no Magic technology)"
	echo "       -k, --engine klayout: Run KLayout DRC"
	echo "       -b, --engine magic,klayout: Run Magic and KLayout DRC"
	echo "       -g, --engine gdscheck: Run gdscheck DRC"
	echo "       -i, --engine davinci: Run DaVinci DRC (ihp-sg13g2 and ihp-sg13cmos5l only)"
	echo "       -c, --clean: Clean output files before running"
	echo "       -l, --level <level>: KLayout/gdscheck/DaVinci DRC level: precheck|macro|regular (default: macro), asap7 runs all KLayout rules at every level"
	echo "          precheck: core FEOL and BEOL rules only"
	echo "          macro: adds off-grid, pin, and zero-area checks, skips chip-level density and antenna"
	echo "          regular: all checks"
	echo "          gdscheck: macro runs the core suite, regular runs main, precheck runs the PDK's precheck suite"
	echo "          (IHP's includes the density rules) or core on gf180mcu, which has no precheck suite"
	echo "          DaVinci: like KLayout, but regular leaves out the extra rules of its deck, which it does not compare with KLayout"
	echo "          (davinci-drc-ihp --maximal runs them)"
	echo "       -R, --no-recommended: Leave out the recommended rules, which are advisory (e.g. Pad.fR and Pad.d1R of the IHP PDKs)"
	echo "          KLayout and DaVinci run them on ihp-sg13g2 and ihp-sg13cmos5l at macro and regular, precheck always leaves them out"
	echo "          -R changes nothing for the other KLayout decks and the gdscheck level suites (gdscheck -s recommended runs them),"
	echo "          and it does not reach Magic, whose full style checks Pad.aR and Pad.bR of the IHP PDKs"
	echo "       -s, --suite <suite>: gdscheck suite, overrides the -l mapping (e.g. density or antenna, 'gdscheck list-suites -p \$PDK' lists them)"
	echo "       -D, --decks <decks>: gdscheck rule decks instead of a suite, comma-separated (e.g. activ,gatpoly, 'gdscheck list-decks -p \$PDK' lists them)"
	echo "          the ihp layer decks include their fill and density rules (e.g. AFil.g in activ, M1.j in metal1), which a single cell can fail although it passes macro"
	echo "       -j, --jobs <n>: Run at most <n> KLayout processes at once (default: 4, or the CPU count if lower)"
	echo "          without -j the sky130 decks all start at once"
	echo "          values above 4 only pay off for large layouts (e.g. 8 to 16 for a chip on a server),"
	echo "          every KLayout process needs about 0.5 GiB RAM plus the layout"
	echo "          gdscheck runs as one process with <n> threads, without -j with one thread per CPU"
	echo "          DaVinci runs on <n> CPUs picked at random, so parallel runs can share some, without -j on all of them"
	echo "       -f, --flatten <pattern>: Flatten the GDS subcells matching <pattern> when Magic reads them (e.g. 'via*'), repeat -f for more patterns"
	echo "          a pattern that matches the top cell is refused, Magic would check an empty cell, and so is <none>"
	echo "       -p, --flatten-pdk: Also flatten the subcells the PDK lists for reading its macros into Magic (libs.tech/magic/read_*_gds.tcl)"
	echo "          e.g. the IO cells and the SRAM of the IHP PDKs, any cell with a matching name is flattened (its errors"
	echo "          are still reported in its parent), and a listed pattern that matches the top cell is left out"
	echo "       -w, --workdir <workdir>: Use <workdir> to store result files (default current dir)"
	echo "       -d, --debug: Enable debug information"
	echo "       --json: Print one JSON object with the result on stdout, all messages go to stderr"
	echo "       --help: Print this text"
	echo "       A long option takes its value as --name value or --name=value"
	echo
}

if [ $# -eq 0 ]; then
	usage
	exit $ERR_NO_PARAM
fi

# prepare the long options for getopts below, a new option gets no letter (see sak_options.sh)
# --------------------------------------------------------------------------------------------

SHORT_OPTS="mkbgicl:Rs:D:j:f:pw:d-:"
# shellcheck disable=SC2034
LONG_OPTS="engine: clean=c level=l no-recommended=R suite=s decks=D jobs=j flatten=f flatten-pdk=p workdir=w debug=d"
# shellcheck source=sak_options.sh
. "$(dirname "$(realpath "$0")")/sak_options.sh"

# set the default behavior
# ------------------------

DEBUG=0
RESDIR=$PWD
RUN_MAGIC=1
RUN_KLAYOUT=0
RUN_GDSCHECK=0
RUN_DAVINCI=0
RUN_CLEAN=0
FLATGLOB=""
PDK_FLATGLOB=0
DRC_LEVEL="macro"
NO_RECOMMENDED=0
GDSCHECK_SUITE=""
GDSCHECK_DECKS=""
JOBS=""
JOBS_SET=0

# check flags
# -----------

while getopts "$SHORT_OPTS" flag; do
	case $flag in
		-)
			# the long options without a letter
			[ $DEBUG -eq 1 ] && echo "[INFO] option --$OPTARG is set."
			case "$OPTARG" in
				engine=*)
					RUN_MAGIC=0
					RUN_KLAYOUT=0
					RUN_GDSCHECK=0
					RUN_DAVINCI=0
					case "${OPTARG#*=}" in
						magic) RUN_MAGIC=1 ;;
						klayout) RUN_KLAYOUT=1 ;;
						magic,klayout|klayout,magic) RUN_MAGIC=1; RUN_KLAYOUT=1 ;;
						gdscheck) RUN_GDSCHECK=1 ;;
						davinci) RUN_DAVINCI=1 ;;
						*) sak_option_error "Unknown engine <${OPTARG#*=}> for --engine (expected magic, klayout, magic,klayout, gdscheck or davinci)" ;;
					esac
					;;
			esac
			;;
		m)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -m is set."
			RUN_MAGIC=1
			RUN_KLAYOUT=0
			RUN_GDSCHECK=0
			RUN_DAVINCI=0
			;;
		k)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -k is set."
			RUN_MAGIC=0
			RUN_KLAYOUT=1
			RUN_GDSCHECK=0
			RUN_DAVINCI=0
			;;
		b)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -b is set."
			RUN_MAGIC=1
			RUN_KLAYOUT=1
			RUN_GDSCHECK=0
			RUN_DAVINCI=0
			;;
		g)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -g is set."
			RUN_MAGIC=0
			RUN_KLAYOUT=0
			RUN_GDSCHECK=1
			RUN_DAVINCI=0
			;;
		i)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -i is set."
			RUN_MAGIC=0
			RUN_KLAYOUT=0
			RUN_GDSCHECK=0
			RUN_DAVINCI=1
			;;
		c)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -c is set."
			RUN_CLEAN=1
			;;
		l)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -l is set to <$OPTARG>."
			DRC_LEVEL="$OPTARG"
			;;
		R)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -R is set."
			NO_RECOMMENDED=1
			;;
		s)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -s is set to <$OPTARG>."
			GDSCHECK_SUITE="$OPTARG"
			;;
		D)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -D is set to <$OPTARG>."
			GDSCHECK_DECKS="$OPTARG"
			;;
		j)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -j is set to <$OPTARG>."
			JOBS="$OPTARG"
			JOBS_SET=1
			;;
		f)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -f is set to <$OPTARG>."
			# one pattern per line, a repeated -f adds one
			FLATGLOB="${FLATGLOB:+$FLATGLOB
}$OPTARG"
			;;
		p)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -p is set."
			PDK_FLATGLOB=1
			;;
		w)
			[ $DEBUG -eq 1 ] && echo "[INFO] flag -w is set to <$OPTARG>."
			# -m so a not-yet-existing (multi-level) workdir still resolves. It is created below.
			RESDIR=$(realpath -m "$OPTARG")
			;;
		d)
			echo "[INFO] DEBUG is enabled!"
			DEBUG=1
			;;
		*)
			;;
    esac
done
shift $((OPTIND-1))

# check that the KLayout/gdscheck/DaVinci DRC level is valid
# ----------------------------------------------------------

case "$DRC_LEVEL" in
	precheck|macro|regular) ;;
	*)
		echo "[ERROR] Unknown KLayout/gdscheck/DaVinci DRC level <$DRC_LEVEL> (expected precheck, macro, or regular)!"
		exit $ERR_NO_PARAM ;;
esac

# check the KLayout process limit (-j), the default is 4 or the CPU count if lower
# --------------------------------------------------------------------------------

# What more processes bring, measured on a 32-thread server (layouts from 0.012 mm2 to a 4 mm2 SoC, details in the pull request that added -j):
# - ihp regular: the 4 parts (main, extra rules, density, antenna) in parallel are 1.2x to 2.8x faster than one after another. Above 4 only one layout gained (a 1.5 mm2 chip, 22 % at -j 8), elsewhere the extra-rules deck sets the time and it cannot be split.
# - ihp precheck/macro: above 4 the rule deck is split into its tables, one process each. Small and medium cells get up to 4x slower, layouts whose single run takes minutes get 1.4x to 2x faster at -j 8 and another 20 % to 25 % at -j 32.
# - gf180mcu: one process with <n> threads. 4 threads are 8 % to 14 % faster than 1, 8 threads help at macro only, 32 threads are slower than 4.
# - sky130: every deck is its own process (2 to 5 by level), the pin check gains nothing from threads.
# Every KLayout process needs about 0.5 GiB RAM plus the layout: -j 4 took 0.6 GiB to 9 GiB, -j 32 took 17 GiB to 22 GiB. So -j 8 to 16 suits a large chip on a server with RAM to spare, -j 1 a batch of small cells.
if [ "$JOBS_SET" -eq 1 ]; then
	case "$JOBS" in
		''|*[!0-9]*|0*)
			echo "[ERROR] -j expects a positive integer (got <$JOBS>)!"
			exit $ERR_NO_PARAM ;;
	esac
else
	JOBS=$(nproc 2>/dev/null || echo 1)
	[ "$JOBS" -gt 4 ] && JOBS=4
fi
[ $DEBUG -eq 1 ] && echo "[INFO] KLayout DRC runs at most $JOBS processes at once."

# check that the PDK environment is set up
# ----------------------------------------

if [ -z "$PDK_ROOT" ]; then
	echo "[ERROR] Variable PDK_ROOT not set!"
	exit $ERR_NO_VAR
fi
if [ -z "$PDK" ]; then
	echo "[ERROR] Variable PDK not set!"
	exit $ERR_NO_VAR
fi
if [ -z "$PDKPATH" ]; then
	echo "[ERROR] Variable PDKPATH not set!"
	exit $ERR_NO_VAR
fi

# check that the PDK is supported
# -------------------------------

if echo "$PDK" | grep -q -i "sky130"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] sky130 PDK selected."
elif echo "$PDK" | grep -q -i "gf180mcu"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] gf180mcu PDK selected."
elif echo "$PDK" | grep -q -i "ihp-sg13g2"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] ihp-sg13g2 PDK selected."
elif echo "$PDK" | grep -q -i "ihp-sg13cmos5l"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] ihp-sg13cmos5l PDK selected."
elif echo "$PDK" | grep -q -i "^ics55"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] ics55 PDK selected."
elif echo "$PDK" | grep -q -i "asap7"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] asap7 PDK selected."
elif echo "$PDK" | grep -q -i "^TR-1um"; then
	[ $DEBUG -eq 1 ] && echo "[INFO] TR-1um PDK selected."
else
	echo "[ERROR] The PDK $PDK is not yet supported!"
	exit $ERR_PDK_NOT_SUPPORTED
fi


# a cellname (or layout file) is required
# ---------------------------------------

if [ -z "$1" ]; then
	echo "[ERROR] No cellname provided!"
	exit $ERR_NO_PARAM
fi

# check if the layout file exists, look into usual directories
# ------------------------------------------------------------

if [ -f "$1" ]; then
	# an exact file was given, accept it only if it has a known layout extension
	case "$1" in
		*.mag|*.mag.gz|*.gds|*.gds.gz)
			CELL_LAY="$1" ;;
		*)
			echo "[ERROR] Unsupported layout format <$1> (expected .mag, .mag.gz, .gds, .gds.gz, .klay.gds)!"
			exit $ERR_UNKNOWN_FILE ;;
	esac
else
	# otherwise derive the layout file from the cellname, resolved against the current dir.
	# The list encodes the lookup priority, the magic view is found before the GDS views.
	CELL_LAY=""
	for _lay in "$1.mag" "$1.mag.gz" "$1.gds" "$1.gds.gz" "$1.klay.gds"; do
		if [ -f "$_lay" ]; then
			CELL_LAY="$_lay"
			break
		fi
	done
	if [ -z "$CELL_LAY" ]; then
		echo "[ERROR] Layout <$1> not found!"
		exit $ERR_FILE_NOT_FOUND
	fi
fi

[ $DEBUG -eq 1 ] && echo "[INFO] Using layout file <$CELL_LAY>."
# a decompressed copy replaces CELL_LAY below, the result files are compared against the layout as given
CELL_LAY_GIVEN="$CELL_LAY"

# check that the required tools are available
# -------------------------------------------

if [ "$RUN_MAGIC" -eq 1 ]; then
	if [ ! -x "$(command -v magic)" ]; then
		echo "[ERROR] Magic could not be found!"
		exit $ERR_CMD_NOT_FOUND
	fi
fi

if [ "$RUN_KLAYOUT" -eq 1 ]; then
	for cmd in klayout python3; do
		if [ ! -x "$(command -v "$cmd")" ]; then
			echo "[ERROR] $cmd could not be found!"
			exit $ERR_CMD_NOT_FOUND
		fi
	done
fi

if [ "$RUN_GDSCHECK" -eq 1 ]; then
	if [ ! -x "$(command -v gdscheck)" ]; then
		echo "[ERROR] gdscheck could not be found!"
		exit $ERR_CMD_NOT_FOUND
	fi
	# gdscheck 0.1 exits 0 even on violations, the evaluation below needs the exit codes of 0.2.0
	case "$(gdscheck --version)" in
		"gdscheck 0.1."*)
			echo "[ERROR] gdscheck 0.2.0 or newer is needed (found <$(gdscheck --version)>)!"
			exit $ERR_CMD_NOT_FOUND
			;;
	esac
fi

if [ "$RUN_DAVINCI" -eq 1 ]; then
	if [ ! -x "$(command -v davinci-drc-ihp)" ]; then
		echo "[ERROR] DaVinci (davinci-drc-ihp) could not be found!"
		exit $ERR_CMD_NOT_FOUND
	fi
fi

# ics55, asap7 and TR-1um have no Magic technology, so Magic DRC is dropped when KLayout DRC also runs and is an error otherwise.
# ----------------------------------------------------------------------------------------------

if [ "$RUN_MAGIC" -eq 1 ] && echo "$PDK" | grep -q -i -E "^ics55|asap7|^TR-1um"; then
	if [ "$RUN_KLAYOUT" -eq 1 ]; then
		echo "[WARNING] Magic DRC is not available for $PDK, running KLayout DRC only."
		RUN_MAGIC=0
	else
		echo "[ERROR] Magic DRC is not available for $PDK, use -k for KLayout DRC!"
		exit $ERR_PDK_NOT_SUPPORTED
	fi
fi

# KLayout DRC is implemented for sky130/gf180mcu/ihp-sg13g2/ihp-sg13cmos5l/ics55/asap7/TR-1um and needs a GDS layout. In each unmet case skip KLayout: warn and continue if Magic DRC also runs, otherwise error out.
# ----------------------------------------------------------------------------------------------

if [ "$RUN_KLAYOUT" -eq 1 ] && ! echo "$PDK" | grep -q -i -E "sky130|gf180mcu|ihp-sg13g2|ihp-sg13cmos5l|^ics55|asap7|^TR-1um"; then
	if [ "$RUN_MAGIC" -eq 1 ]; then
		echo "[WARNING] KLayout DRC for $PDK not yet supported, running Magic DRC only."
		RUN_KLAYOUT=0
	else
		echo "[ERROR] KLayout DRC for $PDK not yet supported!"
		exit $ERR_PDK_NOT_SUPPORTED
	fi
fi
if [ "$RUN_KLAYOUT" -eq 1 ]; then
	case "$CELL_LAY" in
		*.mag|*.mag.gz)
			if [ "$RUN_MAGIC" -eq 1 ]; then
				echo "[WARNING] KLayout DRC needs a GDS layout, running Magic DRC only."
				RUN_KLAYOUT=0
			else
				echo "[ERROR] KLayout DRC needs a GDS layout (got <$CELL_LAY>)!"
				exit $ERR_UNKNOWN_FILE
			fi
			;;
	esac
fi

# gdscheck DRC (-g) carries its own built-in rule decks (sky130A/gf180mcuD/ihp-sg13g2/ihp-sg13cmos5l/asap7 in the image) and needs a GDS layout. -g runs gdscheck alone, so every unmet case errors out.
# ----------------------------------------------------------------------------------------------

if [ "$RUN_GDSCHECK" -eq 1 ]; then
	# the binary lists the suites of every PDK it supports, which also validates -s for the installed version
	GDSCHECK_SUITES=$(gdscheck list-suites --process "$PDK" 2>/dev/null | awk '{print $1}')
	if [ -z "$GDSCHECK_SUITES" ]; then
		echo "[ERROR] gdscheck DRC for $PDK not yet supported!"
		exit $ERR_PDK_NOT_SUPPORTED
	fi
	case "$CELL_LAY" in
		*.mag|*.mag.gz)
			echo "[ERROR] gdscheck DRC needs a GDS layout (got <$CELL_LAY>)!"
			exit $ERR_UNKNOWN_FILE
			;;
	esac
	if [ -n "$GDSCHECK_SUITE" ] && ! echo "$GDSCHECK_SUITES" | grep -q -x -F -e "$GDSCHECK_SUITE"; then
		echo "[ERROR] Unknown gdscheck suite <$GDSCHECK_SUITE> for $PDK (expected one of $(echo "$GDSCHECK_SUITES" | awk '{printf "%s%s", sep, $1; sep=", "}'))!"
		exit $ERR_NO_PARAM
	fi
	if [ -n "$GDSCHECK_DECKS" ]; then
		if [ -n "$GDSCHECK_SUITE" ]; then
			echo "[ERROR] gdscheck runs either a suite (-s) or rule decks (-D), not both!"
			exit $ERR_NO_PARAM
		fi
		# one deck per line, so a space after a comma or a doubled comma does no harm
		GDSCHECK_DECKS=$(echo "$GDSCHECK_DECKS" | tr ',' ' ' | awk '{for (i = 1; i <= NF; i++) print $i}')
		GDSCHECK_DECK_LIST=$(gdscheck list-decks --process "$PDK" 2>/dev/null | awk '{print $1}')
		GDSCHECK_UNKNOWN=$(echo "$GDSCHECK_DECKS" | grep -v -x -F -e "$GDSCHECK_DECK_LIST")
		if [ -n "$GDSCHECK_UNKNOWN" ]; then
			echo "[ERROR] Unknown gdscheck deck <$(echo "$GDSCHECK_UNKNOWN" | awk '{printf "%s%s", sep, $1; sep=","}')> for $PDK (expected one of $(echo "$GDSCHECK_DECK_LIST" | awk '{printf "%s%s", sep, $1; sep=", "}'))!"
			exit $ERR_NO_PARAM
		fi
		GDSCHECK_DECKS=$(echo "$GDSCHECK_DECKS" | awk '{printf "%s%s", sep, $1; sep=","}')
	fi
fi

# DaVinci DRC (-i) has a rule deck for the two IHP PDKs and needs a GDS layout. -i runs DaVinci alone, so every unmet case errors out.
# ----------------------------------------------------------------------------------------------

if [ "$RUN_DAVINCI" -eq 1 ]; then
	case "$PDK" in
		ihp-sg13g2|ihp-sg13cmos5l) ;;
		*)
			echo "[ERROR] DaVinci DRC for $PDK not yet supported!"
			exit $ERR_PDK_NOT_SUPPORTED
			;;
	esac
	case "$CELL_LAY" in
		*.mag|*.mag.gz)
			echo "[ERROR] DaVinci DRC needs a GDS layout (got <$CELL_LAY>)!"
			exit $ERR_UNKNOWN_FILE
			;;
	esac
fi

# define useful variables
# -----------------------

# keep the cell name verbatim (basename only, strip a known layout extension) so names containing dots are not truncated.
# A KLayout-drawn layout uses the <cell>.klay.gds naming convention, so the .klay marker is stripped as well to reach the GDS top cell name.
CELL_NAME=$(basename "$CELL_LAY")
case "$CELL_NAME" in
	*.klay.gds)	CELL_NAME=${CELL_NAME%.klay.gds} ;;
	*.mag.gz)	CELL_NAME=${CELL_NAME%.mag.gz} ;;
	*.gds.gz)	CELL_NAME=${CELL_NAME%.gds.gz} ;;
	*.mag)		CELL_NAME=${CELL_NAME%.mag} ;;
	*.gds)		CELL_NAME=${CELL_NAME%.gds} ;;
esac

# Magic's "gds flatglob" paints a matching cell only into the cells that instantiate it, so a pattern that matches the top cell leaves it empty and the DRC reads clean.
# The shell matches like Magic, except for a negated set [!...], which Magic reads as a plain list of characters.
# Patterns are split on newlines only and never expanded against file names.
if [ "$RUN_MAGIC" -eq 1 ]; then
	case "$CELL_LAY" in
		*.gds|*.gds.gz)
			_ifs=$IFS
			IFS='
'
			set -f
			for _pat in $FLATGLOB; do
				case "$_pat" in
					*\[!*)
						echo "[ERROR] The -f pattern <$_pat> has a negated set [!...], which Magic reads as a plain list of characters!"
						exit $ERR_NO_PARAM ;;
					[Nn][Oo][Nn][Ee])
						echo "[ERROR] The -f pattern <$_pat> would clear the patterns before it, Magic reads <none> as an empty list!"
						exit $ERR_NO_PARAM ;;
				esac
				# shellcheck disable=SC2254
				case "$CELL_NAME" in
					$_pat)
						echo "[ERROR] The -f pattern <$_pat> matches the top cell <$CELL_NAME>: Magic would flatten it away and check an empty cell! Use a pattern that matches subcells only."
						exit $ERR_NO_PARAM ;;
				esac
			done
			# -p adds the patterns of the PDK's lists (gds flatglob lines), and leaves out with a warning one that -f would refuse
			if [ "$PDK_FLATGLOB" -eq 1 ]; then
				_found=0
				set +f
				for _list in "$PDKPATH"/libs.tech/magic/read_*_gds.tcl; do
					set -f
					# a glob without a match stays as it is
					[ -f "$_list" ] || continue
					_found=1
					_n=0
					# a for loop, not a piped while, so that continue skips a pattern in this shell (IFS is a newline here)
					# shellcheck disable=SC2013
					for _pat in $(sed -n 's/^[[:space:]]*gds[[:space:]][[:space:]]*flatglob[[:space:]][[:space:]]*{\{0,1\}\([^[:space:]{};]*\).*/\1/p' "$_list"); do
						_n=$((_n + 1))
						case "$_pat" in
							*\[!*|[Nn][Oo][Nn][Ee])
								echo "[WARNING] The pattern <$_pat> of $(basename "$_list") is left out, -f would refuse it."
								continue ;;
						esac
						# shellcheck disable=SC2254
						case "$CELL_NAME" in
							$_pat)
								echo "[WARNING] The pattern <$_pat> of $(basename "$_list") matches the top cell <$CELL_NAME> and is left out, Magic would check an empty cell."
								continue ;;
						esac
						[ $DEBUG -eq 1 ] && echo "[INFO] -p adds the pattern <$_pat> of $(basename "$_list")."
						FLATGLOB="${FLATGLOB:+$FLATGLOB
}$_pat"
					done
					[ "$_n" -eq 0 ] && echo "[WARNING] $(basename "$_list") holds no gds flatglob line that -p can read."
				done
				set -f
				[ "$_found" -eq 0 ] && echo "[WARNING] The PDK $PDK has no flatglob lists (libs.tech/magic/read_*_gds.tcl), -p flattens nothing."
			fi
			set +f
			IFS=$_ifs
			;;
	esac
fi

# run dir holding the Magic DRC report, log, and generated extract script. It is wiped at the start of each Magic run.
MAGIC_RUNDIR="$RESDIR/${CELL_NAME}.magic.drc"
EXT_SCRIPT="$MAGIC_RUNDIR/drc_$CELL_NAME.tcl"
# run dir holding the gf180mcu/ihp/ics55/asap7/TR-1um KLayout DRC report(s) (.lyrdb) and log, sky130 writes its reports directly into $RESDIR
KLAYOUT_RUNDIR="$RESDIR/${CELL_NAME}.klayout.drc"
# run dir holding the gdscheck DRC report (.lyrdb) and log
GDSCHECK_RUNDIR="$RESDIR/${CELL_NAME}.gdscheck.drc"
# run dir holding the DaVinci DRC report(s) (.lyrdb) and logs
DAVINCI_RUNDIR="$RESDIR/${CELL_NAME}.davinci.drc"
# GDS only: magic writes this marker if the GDS top cell is not named like the loaded cell. It is checked after the run.
CELL_MISMATCH_MARKER="$MAGIC_RUNDIR/drc_$CELL_NAME.cellmismatch"
[ ! -d "$RESDIR" ] && mkdir -p "$RESDIR"

# remove old result files when requested (-c)
# -------------------------------------------

if [ "$RUN_CLEAN" -eq 1 ]; then
	rm -f  -- "$RESDIR"/*.magic.*.rpt "$RESDIR"/*.magic.*.log
	rm -f  -- "$RESDIR"/*.klayout.*.xml "$RESDIR"/*.klayout.*.log
	rm -rf -- "$RESDIR"/*.magic.drc
	rm -rf -- "$RESDIR"/*.klayout.drc
	rm -rf -- "$RESDIR"/*.gdscheck.drc
	rm -rf -- "$RESDIR"/*.davinci.drc
fi

# decompress gzipped layout views, magic cannot read them directly (gdscheck and DaVinci read gzip themselves, so their runs skip this)
# ----------------------------------------------------------------

GZ_TMP=""
if [ "$RUN_MAGIC" -eq 1 ] || [ "$RUN_KLAYOUT" -eq 1 ]; then
	case "$CELL_LAY" in
		*.gds.gz)
			GZ_TMP="$RESDIR/${CELL_NAME}.drctmp.gds"
			;;
		*.mag.gz)
			GZ_TMP="$RESDIR/${CELL_NAME}.drctmp.mag"
			;;
	esac
fi
if [ -n "$GZ_TMP" ]; then
	[ $DEBUG -eq 1 ] && echo "[INFO] Decompressing <$CELL_LAY> to <$GZ_TMP>."
	gunzip -c "$CELL_LAY" > "$GZ_TMP"
	CELL_LAY="$GZ_TMP"
fi

# initial checks passed, start working
# ------------------------------------

echo "[INFO] Running DRC of <$CELL_LAY>."
echo "[INFO] Results are put into <$RESDIR>."
[ "$NO_RECOMMENDED" -eq 1 ] && echo "[INFO] -R leaves out the recommended rules of the KLayout and DaVinci decks."

# ============================================================================
# Magic DRC
# ============================================================================

if [ "$RUN_MAGIC" -eq 1 ]; then
	echo "[INFO] Launching Magic DRC..."
	[ "$NO_RECOMMENDED" -eq 1 ] && echo "[WARNING] -R does not reach Magic, which checks the recommended rules of its tech file (e.g. Pad.aR and Pad.bR of the IHP PDKs)."

	# the run dir is wiped so its contents only reflect this run
	rm -rf "$MAGIC_RUNDIR"
	mkdir -p "$MAGIC_RUNDIR"

	# generate the DRC script for Magic, match the file extension only, not an occurrence in the path
	case "$CELL_LAY" in
		*.mag)
			[ $DEBUG -eq 1 ] && echo "[INFO] Magic runs DRC on the .mag file."
			{
				echo "crashbackups stop"
				echo "load $CELL_LAY"
			} > "$EXT_SCRIPT"
			;;
		*.gds)
			[ $DEBUG -eq 1 ] && echo "[INFO] Magic runs DRC on the .gds file."
			{
				echo "crashbackups stop"
				# one line per pattern, braces keep Tcl from substituting [...] and \ in it, printf keeps dash's echo from rewriting \
				[ -n "$FLATGLOB" ] && printf '%s\n' "$FLATGLOB" | while IFS= read -r _pat; do [ -n "$_pat" ] && printf 'gds flatglob {%s}\n' "$_pat"; done
				echo "gds read $CELL_LAY"
				# Magic loads the cell named $CELL_NAME. If the GDS has no such top cell it would silently load an empty cell and report a clean DRC. So check for it first and, if missing, write the found top cells to a marker and quit.
				echo "if {[lsearch [cellname list topcells] {${CELL_NAME}}] < 0} {"
				echo "    set _fp [open {${CELL_MISMATCH_MARKER}} w]"
				echo "    puts \$_fp [cellname list topcells]"
				echo "    close \$_fp"
				echo "    quit -noprompt"
				echo "}"
				echo "load $CELL_NAME"
			} > "$EXT_SCRIPT"
			;;
		*)
			echo "[ERROR] Unknown file format for Magic DRC!"
			exit $ERR_UNKNOWN_FILE
			;;
	esac
	{
		echo "set drc_rpt_path $MAGIC_RUNDIR/$CELL_NAME.magic.drc.rpt"
		# shellcheck disable=SC2016
		echo 'set fout [open $drc_rpt_path w]'
		echo 'set oscale [cif scale out]'
		echo "set cell_name $CELL_NAME"

		echo 'select top cell'
		# drc listall why drops a marker outside the box, such as the one beside a too narrow wire on the cell edge: grow the box beyond the largest rule distance (10.05 um on gf180mcuD)
		echo 'box grow c 20um'
		echo 'drc euclidean on'
		echo 'drc style drc(full)'
		echo 'drc check'
		echo 'set drcresult [drc listall why]'
		# drc check only queues the subcells, so the list misses their errors under a top cell without shapes of its own.
		# drc catchup checks them, but took about 10 times as long on the 64x64 SRAM of ihp-sg13g2, so it runs only when the list is empty.
		# shellcheck disable=SC2016
		echo 'if {$drcresult eq {}} {'
		echo '  drc catchup'
		echo '  set drcresult [drc listall why]'
		echo '}'

		echo 'set count 0'
		# shellcheck disable=SC2016
		echo 'puts $fout "$cell_name"'
		# shellcheck disable=SC2016
		echo 'puts $fout "----------------------------------------"'
		# shellcheck disable=SC2016
		echo 'foreach {errtype coordlist} $drcresult {'
		# shellcheck disable=SC2016
		echo '  puts $fout $errtype'
		# shellcheck disable=SC2016
		echo '  puts $fout "----------------------------------------"'
		# shellcheck disable=SC2016
		echo '  foreach coord $coordlist {'
		# shellcheck disable=SC2016
		echo '    set bllx [expr {$oscale * [lindex $coord 0]}]'
		# shellcheck disable=SC2016
		echo '    set blly [expr {$oscale * [lindex $coord 1]}]'
		# shellcheck disable=SC2016
		echo '    set burx [expr {$oscale * [lindex $coord 2]}]'
		# shellcheck disable=SC2016
		echo '    set bury [expr {$oscale * [lindex $coord 3]}]'
		# shellcheck disable=SC2016
		echo '    set coords [format " %.3fum %.3fum %.3fum %.3fum" $bllx $blly $burx $bury]'
		# shellcheck disable=SC2016
		echo '    puts $fout "$coords"'
		# shellcheck disable=SC2016
		echo '    set count [expr {$count + 1} ]'
		echo '  }'
		# shellcheck disable=SC2016
		echo '  puts $fout "----------------------------------------"'
		echo '}'
		# shellcheck disable=SC2016
		echo 'puts $fout "\[INFO\] COUNT: $count"'
		# shellcheck disable=SC2016
		echo 'puts $fout "\[INFO\] Should be divided by 3 or 4"'
		# shellcheck disable=SC2016
		echo 'puts $fout ""'
		# shellcheck disable=SC2016
		echo 'close $fout'
		echo 'quit -noprompt'
	} >> "$EXT_SCRIPT"

	# run the DRC in the background, the result is evaluated after the wait below
	magic -dnull -noconsole \
		-rcfile "$PDKPATH/libs.tech/magic/$PDK.magicrc" \
		"$EXT_SCRIPT" \
		> "$MAGIC_RUNDIR/$CELL_NAME.magic.drc.log" 2>&1 &
fi

# ============================================================================
# KLayout DRC (per PDK deck or run_drc.py wrapper)
# ============================================================================

# run the given parts in at most <lanes> background lanes, each lane works through its parts one after another. The parts are dealt in snake order (lane 1, 2, ..., n, n, ..., 2, 1, 1, ...), so the long parts listed first land in different lanes.
run_lanes() {
	_lanes=$1
	_func=$2
	shift 2
	_l=0
	while [ "$_l" -lt "$_lanes" ]; do
		eval "_lane_$_l=''"
		_l=$((_l + 1))
	done
	_i=0
	for _part in "$@"; do
		_l=$((_i % (2 * _lanes)))
		[ "$_l" -ge "$_lanes" ] && _l=$((2 * _lanes - 1 - _l))
		eval "_lane_$_l=\"\$_lane_$_l $_part\""
		_i=$((_i + 1))
	done
	_l=0
	while [ "$_l" -lt "$_lanes" ]; do
		eval "_parts=\$_lane_$_l"
		if [ -n "$_parts" ]; then
			# shellcheck disable=SC2086
			( for _part in $_parts; do "$_func" "$_part"; done ) &
		fi
		_l=$((_l + 1))
	done
}

# run one sky130 deck in the foreground, report <cell>.klayout.drc.<deck>.xml, the log <cell>.klayout.drc.<deck>.log ends with the KLayout exit status
sky130_deck() {
	_base="$RESDIR/$CELL_NAME.klayout.drc.$1"
	case "$1" in
		# off-grid is folded into the FEOL pass (on for macro/regular, off for precheck)
		feol)		set -- -rd feol=true -rd beol=false -rd offgrid="$SKY130_OFFGRID" -r "$PDKPATH/libs.tech/klayout/drc/${PDK}_mr.drc" ;;
		beol)		set -- -rd feol=false -rd beol=true -rd offgrid=false -r "$PDKPATH/libs.tech/klayout/drc/${PDK}_mr.drc" ;;
		# chip-level fill check
		density)	set -- -r "$PDKPATH/libs.tech/klayout/drc/met_min_ca_density.lydrc" ;;
		# pin/label check, more threads bring no gain here
		pincheck)	set -- -rd threads=1 -rd flat_mode=true -r "$PDKPATH/libs.tech/klayout/drc/pin_label_purposes_overlapping_drawing.rb.drc" ;;
		# zero-area geometry
		zeroarea)	set -- -r "$PDKPATH/libs.tech/klayout/drc/zeroarea.rb.drc" ;;
	esac
	klayout -b -rd input="$CELL_LAY" -rd report="$_base.xml" "$@" > "$_base.log" 2>&1
	echo "[INFO] KLayout exit status: $?" >> "$_base.log"
}

# run one ihp part in the foreground, its log is <dir>/<cell>.drc.log. main and all write into $KLAYOUT_RUNDIR, the other parts into a subfolder named after them.
# main, density, antenna, and all go through run_drc.py. maximal runs the extra-rules deck directly with the switches run_drc.py would pass, because run_drc.py can only run it after main, and its log ends with the KLayout exit status.
# shellcheck disable=SC2086
ihp_part() {
	_dir="$KLAYOUT_RUNDIR"
	case "$1" in
		main|all)	;;
		*)		_dir="$KLAYOUT_RUNDIR/$1"; mkdir -p "$_dir" ;;
	esac
	case "$1" in
		maximal)
			klayout -b \
				-rd input="$CELL_LAY" \
				-rd topcell="$CELL_NAME" \
				-rd report="$_dir/$CELL_NAME.maximal.lyrdb" \
				-rd log="$_dir/$CELL_NAME.maximal.log" \
				-rd threads=1 \
				-rd run_mode=deep \
				-rd no_recommended="$IHP_NO_RECOMMENDED" \
				-rd no_offgrid=false \
				-r "$IHP_MAXIMAL" \
				> "$_dir/$CELL_NAME.drc.log" 2>&1
			echo "[INFO] KLayout exit status: $?" >> "$_dir/$CELL_NAME.drc.log"
			return ;;
		main)		set -- --disable_extra_rules --no_density --mp=1 --density_thr=1 ;;
		density)	set -- --density_only --mp=1 --density_thr=1 ;;
		antenna)	set -- --antenna_only --mp=1 --density_thr=1 ;;
		all)		set -- $DRC_FLAGS --mp="$IHP_MP" --density_thr="$IHP_THR" ;;
	esac
	[ "$IHP_NO_RECOMMENDED" = "true" ] && set -- "$@" --no_recommended
	python3 "$PDKPATH/libs.tech/klayout/tech/drc/run_drc.py" \
		--path="$CELL_LAY" \
		--topcell="$CELL_NAME" \
		--run_dir="$_dir" \
		"$@" \
		> "$_dir/$CELL_NAME.drc.log" 2>&1
}

if [ "$RUN_KLAYOUT" -eq 1 ]; then
	echo "[INFO] Launching KLayout DRC..."

	# remove old result files so they only reflect this run
	rm -f "$RESDIR/$CELL_NAME".klayout.*.xml

	if echo "$PDK" | grep -q -i "sky130"; then
		# map the DRC level onto the sky130 decks, the FEOL and BEOL core rules always run
		# precheck: core rules only
		# macro: adds off-grid, pin, and zero-area, skips chip-level density
		# regular: all checks
		# SKY130_DENSITY/PIN/ZEROAREA and SKY130_DECKS are read again in the evaluate-results section below
		SKY130_OFFGRID=true
		SKY130_DENSITY=1
		SKY130_PIN=1
		SKY130_ZEROAREA=1
		case "$DRC_LEVEL" in
			precheck)	SKY130_OFFGRID=false; SKY130_DENSITY=0; SKY130_PIN=0; SKY130_ZEROAREA=0 ;;
			macro)		SKY130_DENSITY=0 ;;
		esac

		# every deck is its own KLayout process, listed longest first (on sky130_sram_1kbyte: BEOL 34 s, FEOL 25 s, pin check 11 s, density 5 s, zero-area 2.5 s)
		SKY130_DECKS="beol feol"
		[ "$SKY130_PIN" -eq 1 ] && SKY130_DECKS="$SKY130_DECKS pincheck"
		[ "$SKY130_DENSITY" -eq 1 ] && SKY130_DECKS="$SKY130_DECKS density"
		[ "$SKY130_ZEROAREA" -eq 1 ] && SKY130_DECKS="$SKY130_DECKS zeroarea"
		# without -j all decks start at once as before, on a small cell most of each deck is the 2.5 s KLayout start
		SKY130_LANES=0
		for _deck in $SKY130_DECKS; do
			SKY130_LANES=$((SKY130_LANES + 1))
		done
		[ "$JOBS_SET" -eq 1 ] && [ "$JOBS" -lt "$SKY130_LANES" ] && SKY130_LANES=$JOBS
		# shellcheck disable=SC2086
		run_lanes "$SKY130_LANES" sky130_deck $SKY130_DECKS
	elif echo "$PDK" | grep -q -i "gf180mcu"; then
		# gf180mcu runs the gf180mcu.drc framework deck directly. The scope is selected with -rd decks=<comma-separated tags>, a leading '-' excludes a tag.
		# precheck: core rules only, drops off-grid, density, dummy COMP and antenna
		# macro: skips chip-level density, dummy COMP and antenna
		# regular: all checks
		# dummy COMP is chip fill like density: DCF.1a fires on any block over 40 um without COMP
		case "$DRC_LEVEL" in
			precheck)	DRC_DECKS="all,-offgrid,-density,-dummy_comp,-antenna" ;;
			macro)		DRC_DECKS="all,-density,-dummy_comp,-antenna" ;;
			regular)	DRC_DECKS="all" ;;
		esac
		rm -rf "$KLAYOUT_RUNDIR"
		mkdir -p "$KLAYOUT_RUNDIR"
		KLAYOUT_PARTS="gf180"
		# a single process with -j threads. variant=$PDK selects the matching gf180mcu stack preset (metal_top/metal_level/mim_option). The log ends with the KLayout exit status.
		{
			klayout -b \
				-rd input="$CELL_LAY" \
				-rd report="$KLAYOUT_RUNDIR/$CELL_NAME.lyrdb" \
				-rd topcell="$CELL_NAME" \
				-rd variant="$PDK" \
				-rd run_mode=deep \
				-rd threads="$JOBS" \
				-rd decks="$DRC_DECKS" \
				-r "$PDKPATH/libs.tech/klayout/tech/drc/gf180mcu.drc" \
				> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log" 2>&1
			echo "[INFO] KLayout exit status: $?" >> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log"
		} &
	elif echo "$PDK" | grep -q -i "asap7"; then
		# asap7 runs the ASAP7_for_KLayout deck as a single process with -j threads. The deck has no rule selection, so
		# every level runs all rules. The log ends with the KLayout exit status.
		rm -rf "$KLAYOUT_RUNDIR"
		mkdir -p "$KLAYOUT_RUNDIR"
		KLAYOUT_PARTS="asap7"
		{
			klayout -b \
				-rd input="$CELL_LAY" \
				-rd report="$KLAYOUT_RUNDIR/$CELL_NAME.lyrdb" \
				-rd topcell="$CELL_NAME" \
				-rd threads="$JOBS" \
				-r "$PDKPATH/libs.tech/klayout/drc/asap7.lydrc" \
				> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log" 2>&1
			echo "[INFO] KLayout exit status: $?" >> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log"
		} &
	elif echo "$PDK" | grep -q -i -E "ihp-sg13g2|ihp-sg13cmos5l"; then
		# the ihp-sg13g2 and ihp-sg13cmos5l wrappers share the same CLI, both write their .lyrdb report(s) into --run_dir
		# precheck: minimal foundry precheck rule set, drops density, off-grid, angle, extra, and recommended rules
		# macro: skips chip-level density and the extra rules
		# regular: all checks plus antenna
		case "$DRC_LEVEL" in
			precheck)	DRC_FLAGS="--precheck_drc --no_density --no_offgrid --no_angle --disable_extra_rules --no_recommended" ;;
			macro)		DRC_FLAGS="--no_density --disable_extra_rules" ;;
			regular)	DRC_FLAGS="--antenna" ;;
		esac
		# -R leaves out the recommended rules at macro and regular as well, ihp_part passes it to every part
		IHP_NO_RECOMMENDED=false
		[ "$NO_RECOMMENDED" -eq 1 ] && [ "$DRC_LEVEL" != "precheck" ] && IHP_NO_RECOMMENDED=true
		rm -rf "$KLAYOUT_RUNDIR"
		mkdir -p "$KLAYOUT_RUNDIR"
		# the extra-rules deck of this PDK (sg13g2_maximal.drc, sg13cmos5l_maximal.drc)
		IHP_MAXIMAL="$PDKPATH/libs.tech/klayout/tech/drc/rule_decks/${PDK#ihp-}_maximal.drc"
		# --mp > 1 starts one KLayout process per rule table (37 in ihp-sg13g2), each reading the layout and deriving its layers again. That only pays off for large layouts, so it is used above -j 4 only. --density_thr reaches every process as its thread count.
		if [ "$JOBS" -gt 4 ]; then
			IHP_MP=$JOBS
			IHP_THR=1
		else
			IHP_MP=1
			IHP_THR=$JOBS
		fi
		if [ "$DRC_LEVEL" = "regular" ] && [ "$JOBS" -le 4 ] && [ -f "$IHP_MAXIMAL" ]; then
			# regular runs four decks, which run_drc.py --mp=1 runs one after another. As separate parts they run in up to 4 lanes, main and the extra rules (the long ones) in different lanes.
			KLAYOUT_PARTS="main maximal density antenna"
			# shellcheck disable=SC2086
			run_lanes "$JOBS" ihp_part $KLAYOUT_PARTS
		else
			KLAYOUT_PARTS="all"
			ihp_part all &
		fi
	elif echo "$PDK" | grep -q -i "^ics55"; then
		# ics55 runs ics55.drc of icsprout55-openpdk, translated from the vendor Calibre deck (not foundry sign-off).
		# precheck and macro: skip the chip-level density and chip-edge rules
		# regular: all checks
		case "$DRC_LEVEL" in
			precheck|macro)	DRC_FLAGS="-rd DENSITY_RULES=NO -rd CHIPEDGE_CHECK=NO" ;;
			regular)	DRC_FLAGS="" ;;
		esac
		rm -rf "$KLAYOUT_RUNDIR"
		mkdir -p "$KLAYOUT_RUNDIR"
		KLAYOUT_PARTS="ics55"
		# a single process with -j threads. The log ends with the KLayout exit status.
		{
			# shellcheck disable=SC2086
			klayout -b \
				-rd input="$CELL_LAY" \
				-rd topcell="$CELL_NAME" \
				-rd report="$KLAYOUT_RUNDIR/$CELL_NAME.lyrdb" \
				-rd threads="$JOBS" \
				$DRC_FLAGS \
				-r "$PDKPATH/libs.tech/klayout/drc/ics55.drc" \
				> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log" 2>&1
			echo "[INFO] KLayout exit status: $?" >> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log"
		} &
	elif echo "$PDK" | grep -q -i "^TR-1um"; then
		# TR-1um runs the drawing-layer deck of OpenSUSI. It has no rule groups, so every DRC level runs all rules.
		rm -rf "$KLAYOUT_RUNDIR"
		mkdir -p "$KLAYOUT_RUNDIR"
		KLAYOUT_PARTS="tr1um"
		# a single process. The log ends with the KLayout exit status.
		{
			klayout -b \
				-rd input="$CELL_LAY" \
				-rd top_cell="$CELL_NAME" \
				-rd report="$KLAYOUT_RUNDIR/$CELL_NAME.lyrdb" \
				-r "$PDKPATH/libs.tech/klayout/tech/drc/run.drc" \
				> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log" 2>&1
			echo "[INFO] KLayout exit status: $?" >> "$KLAYOUT_RUNDIR/$CELL_NAME.drc.log"
		} &
	fi
fi

# ============================================================================
# gdscheck DRC (standalone engine with built-in rule decks)
# ============================================================================

if [ "$RUN_GDSCHECK" -eq 1 ]; then
	echo "[INFO] Launching gdscheck DRC..."

	# map the DRC level onto the gdscheck suites unless -s selected one or -D selected decks
	# precheck: the PDK's precheck suite. IHP's is the published open-source subset and includes the density/fill rules unlike the KLayout precheck level, sky130A's matches that level
	# macro: core suite, all geometric rules minus density/fill and antenna
	# regular: main suite, every per-layer deck including density and antenna
	# none of them holds the recommended rules, gdscheck keeps those in the suite recommended, so -R changes nothing here
	if [ -z "$GDSCHECK_SUITE" ] && [ -z "$GDSCHECK_DECKS" ]; then
		case "$DRC_LEVEL" in
			precheck)	GDSCHECK_SUITE="precheck" ;;
			macro)		GDSCHECK_SUITE="core" ;;
			regular)	GDSCHECK_SUITE="main" ;;
		esac
		# gf180mcu has no precheck suite, so its precheck level runs core like macro
		if [ "$GDSCHECK_SUITE" = "precheck" ] && echo "$PDK" | grep -q -i "gf180mcu"; then
			GDSCHECK_SUITE="core"
		fi
	fi
	if [ -n "$GDSCHECK_DECKS" ]; then
		GDSCHECK_SELECT="--deck"
		GDSCHECK_RULES=$GDSCHECK_DECKS
	else
		GDSCHECK_SELECT="--suite"
		GDSCHECK_RULES=$GDSCHECK_SUITE
	fi
	[ $DEBUG -eq 1 ] && echo "[INFO] Using gdscheck ${GDSCHECK_SELECT#--} <$GDSCHECK_RULES>."

	# the run dir is wiped so its contents only reflect this run
	rm -rf "$GDSCHECK_RUNDIR"
	mkdir -p "$GDSCHECK_RUNDIR"

	# gdscheck is one process, its memory hardly grows with threads and it gains up to every CPU (ihp-sg13g2 AMS template chip, core suite: 375 s with 1 thread, 184 s with 4, 99 s with 14, 3.6 to 4.0 GiB each), so without -j it takes one thread per CPU
	# --threads 0 lets gdscheck count the CPUs itself, which honors a CPU quota (docker --cpus) that nproc ignores: under --cpus 4 on 14 CPUs, 14 threads took 309 s and 4 threads 146 s
	if [ "$JOBS_SET" -eq 1 ]; then
		GDSCHECK_THREADS=$JOBS
	else
		GDSCHECK_THREADS=0
	fi
	[ $DEBUG -eq 1 ] && echo "[INFO] gdscheck runs with $GDSCHECK_THREADS threads (0: one per available CPU)."

	# net extraction is lazy and runs only for net-aware rules (antenna ratios, different-net spacings), so --no-connectivity would only skip those
	gdscheck run \
		--input "$CELL_LAY" \
		--process "$PDK" \
		"$GDSCHECK_SELECT" "$GDSCHECK_RULES" \
		--topcell "$CELL_NAME" \
		--report "$GDSCHECK_RUNDIR/$CELL_NAME.lyrdb" \
		--threads "$GDSCHECK_THREADS" \
		> "$GDSCHECK_RUNDIR/$CELL_NAME.drc.log" 2>&1 &
	GDSCHECK_PID=$!
fi

# ============================================================================
# DaVinci DRC (rule deck for ihp-sg13g2 and ihp-sg13cmos5l)
# ============================================================================

if [ "$RUN_DAVINCI" -eq 1 ]; then
	echo "[INFO] Launching DaVinci DRC..."

	# the same rule groups as the KLayout levels of the ihp PDKs
	# precheck: minimal foundry precheck rule set, drops density, off-grid, angle, and recommended rules like the KLayout level, so the deck warns that its minimum run is incomplete
	# macro: skips chip-level density
	# regular: all checks plus antenna, without the extra rules of the deck (--maximal): it does not compare them with KLayout, and they flag layouts KLayout passes, e.g. Cnt.b1 at the corners of single-row contact rings
	case "$DRC_LEVEL" in
		precheck)	DAVINCI_FLAGS="--minimum_drc --no_density --no_recommended" ;;
		macro)		DAVINCI_FLAGS="--no_density" ;;
		regular)	DAVINCI_FLAGS="--antenna" ;;
	esac
	# -R leaves out the recommended rules at macro and regular as well
	[ "$NO_RECOMMENDED" -eq 1 ] && [ "$DRC_LEVEL" != "precheck" ] && DAVINCI_FLAGS="$DAVINCI_FLAGS --no_recommended"

	# the run dir is wiped so its contents only reflect this run
	rm -rf "$DAVINCI_RUNDIR"
	mkdir -p "$DAVINCI_RUNDIR"

	# the rule values of the installed PDK, which its KLayout deck uses as well. Without the file the deck takes its own copy.
	_proc=${PDK#ihp-}
	set -- --process="$_proc"
	_values="$PDKPATH/libs.tech/klayout/python/${_proc}_pycell_lib/${_proc}_tech_mod.json"
	[ -f "$_values" ] && set -- "$@" --drc_json="$_values"

	# the deck plans its processes and threads from the CPUs it may use and ignores --max_threads, so -j limits those CPUs. They are picked at random, so parallel runs share fewer of them, but they can still overlap.
	DAVINCI_CPUS=0
	[ "$JOBS_SET" -eq 1 ] && DAVINCI_CPUS=$JOBS
	# --device=cpu: the reports are the same on a GPU, but only the CPU is tested in this image
	# shellcheck disable=SC2086
	python3 -c '
import os, random, sys
n = int(sys.argv[1])
cpus = sorted(os.sched_getaffinity(0))
if 0 < n < len(cpus):
    os.sched_setaffinity(0, random.sample(cpus, n))
os.execvp(sys.argv[2], sys.argv[2:])
' "$DAVINCI_CPUS" davinci-drc-ihp \
		"$@" \
		--path="$CELL_LAY" \
		--topcell="$CELL_NAME" \
		--run_dir="$DAVINCI_RUNDIR" \
		--device=cpu \
		$DAVINCI_FLAGS \
		> "$DAVINCI_RUNDIR/$CELL_NAME.drc.log" 2>&1 &
	DAVINCI_PID=$!
fi

# wait for all runs to finish
# ---------------------------

# gdscheck gives its verdict as exit code, which only a wait on its PID returns
if [ "$RUN_GDSCHECK" -eq 1 ]; then
	wait "$GDSCHECK_PID"
	GDSCHECK_RC=$?
fi
if [ "$RUN_DAVINCI" -eq 1 ]; then
	wait "$DAVINCI_PID"
	DAVINCI_RC=$?
fi
wait
echo "---"

# the decompressed layout is no longer needed after the DRC runs
[ -n "$GZ_TMP" ] && rm -f "$GZ_TMP"

# ============================================================================
# evaluate results
# ============================================================================

DRC_CLEAN=1

if [ "$RUN_MAGIC" -eq 1 ]; then
	[ $DEBUG -eq 0 ] && rm -f "$EXT_SCRIPT"

	# GDS top cell did not match the loaded cell name (marker written by magic above), report the specific cause instead of the generic error below
	if [ -f "$CELL_MISMATCH_MARKER" ]; then
		echo "[ERROR] GDS top cell does not match <$CELL_NAME>!"
		echo "[ERROR] GDS top cell(s) found: <$(cat "$CELL_MISMATCH_MARKER")>."
		echo "[ERROR] Rename the layout file/cell so they match, then re-run."
		rm -f "$CELL_MISMATCH_MARKER"
		exit $ERR_NO_OUTPUT
	fi

	if [ ! -f "$MAGIC_RUNDIR/$CELL_NAME.magic.drc.rpt" ]; then
		echo "[ERROR] Magic DRC produced no report, see <$MAGIC_RUNDIR/$CELL_NAME.magic.drc.log>!"
		exit $ERR_NO_OUTPUT
	fi

	JSON_REPORTS="$JSON_REPORTS
$MAGIC_RUNDIR/$CELL_NAME.magic.drc.rpt"
	if grep -q "COUNT: 0" "$MAGIC_RUNDIR/$CELL_NAME.magic.drc.rpt"; then
		echo "[INFO] Magic DRC is clean!"
	else
		echo "[INFO] Magic DRC errors found! Check <$MAGIC_RUNDIR/$CELL_NAME.magic.drc.rpt>!"
		DRC_CLEAN=0
	fi
fi

if [ "$RUN_KLAYOUT" -eq 1 ] && echo "$PDK" | grep -q -i "sky130"; then
	# SKY130_DENSITY/PIN/ZEROAREA were set in the KLayout launch section above and gate which per-check reports exist at this level
	# a deck that crashed may still have left a report. KLayout logs an uncaught error as "ERROR: ...", and sky130_deck ends every log with the KLayout exit status.
	# The pin check exits 2 to 127 when it finds something (1 is its internal error, 128 and up a signal). The zero-area deck exits with its finding count modulo 256, so its status cannot tell a crash. The other decks exit 0.
	for _deck in $SKY130_DECKS; do
		_log="$RESDIR/$CELL_NAME.klayout.drc.$_deck.log"
		_rc=$(tail -n 1 "$_log" 2>/dev/null | sed -n 's/^\[INFO\] KLayout exit status: \([0-9][0-9]*\)$/\1/p')
		_failed=0
		[ -z "$_rc" ] && _failed=1
		grep -q "^ERROR: " "$_log" 2>/dev/null && _failed=1
		case "$_deck" in
			pincheck)	{ [ "${_rc:-1}" -eq 1 ] || [ "${_rc:-1}" -ge 128 ]; } && _failed=1 ;;
			zeroarea)	;;
			*)		[ "$_rc" = "0" ] || _failed=1 ;;
		esac
		if [ "$_failed" -eq 1 ]; then
			echo "[ERROR] KLayout $_deck DRC failed, see <$_log>!"
			exit $ERR_NO_OUTPUT
		fi
	done
	for _deck in $SKY130_DECKS; do
		JSON_REPORTS="$JSON_REPORTS
$RESDIR/$CELL_NAME.klayout.drc.$_deck.xml"
	done
	# each KLayout report violation is one <item> regardless of its geometry type (edge pair, polygon, edge, ...), so count the <item> occurrences
	if [ ! -f "$RESDIR/$CELL_NAME.klayout.drc.feol.xml" ]; then
		echo "[ERROR] KLayout DRC produced no report, see the matching .log in <$RESDIR>!"
		exit $ERR_NO_OUTPUT
	fi
	DRC_ERRORS=$(grep -c "<item>" "$RESDIR/$CELL_NAME.klayout.drc.feol.xml")
	if [ "$DRC_ERRORS" -ne 0 ]; then
		echo "[INFO] KLayout $DRC_ERRORS FEOL DRC errors found! Check <$RESDIR/$CELL_NAME.klayout.drc.feol.xml>!"
		DRC_CLEAN=0
	else
		echo "[INFO] KLayout FEOL DRC is clean!"
	fi

	if [ ! -f "$RESDIR/$CELL_NAME.klayout.drc.beol.xml" ]; then
		echo "[ERROR] KLayout DRC produced no report, see the matching .log in <$RESDIR>!"
		exit $ERR_NO_OUTPUT
	fi
	DRC_ERRORS=$(grep -c "<item>" "$RESDIR/$CELL_NAME.klayout.drc.beol.xml")
	if [ "$DRC_ERRORS" -ne 0 ]; then
		echo "[INFO] KLayout $DRC_ERRORS BEOL DRC errors found! Check <$RESDIR/$CELL_NAME.klayout.drc.beol.xml>!"
		DRC_CLEAN=0
	else
		echo "[INFO] KLayout BEOL DRC is clean!"
	fi

	if [ "$SKY130_DENSITY" -eq 1 ]; then
		if [ ! -f "$RESDIR/$CELL_NAME.klayout.drc.density.xml" ]; then
			echo "[ERROR] KLayout DRC produced no report, see the matching .log in <$RESDIR>!"
			exit $ERR_NO_OUTPUT
		fi
		DENSITY_ERRORS=$(grep -c "<item>" "$RESDIR/$CELL_NAME.klayout.drc.density.xml")
		if [ "$DENSITY_ERRORS" -ne 0 ]; then
			echo "[INFO] KLayout $DENSITY_ERRORS density errors found! Check <$RESDIR/$CELL_NAME.klayout.drc.density.xml>!"
			DRC_CLEAN=0
		else
			echo "[INFO] KLayout metal density DRC is clean!"
		fi
	fi

	if [ "$SKY130_PIN" -eq 1 ]; then
		if [ ! -f "$RESDIR/$CELL_NAME.klayout.drc.pincheck.xml" ]; then
			echo "[ERROR] KLayout DRC produced no report, see the matching .log in <$RESDIR>!"
			exit $ERR_NO_OUTPUT
		fi
		PINCHECK_ERRORS=$(grep -c "<item>" "$RESDIR/$CELL_NAME.klayout.drc.pincheck.xml")
		if [ "$PINCHECK_ERRORS" -ne 0 ]; then
			echo "[INFO] KLayout $PINCHECK_ERRORS pin errors found! Check <$RESDIR/$CELL_NAME.klayout.drc.pincheck.xml>!"
			DRC_CLEAN=0
		else
			echo "[INFO] KLayout pin check DRC is clean!"
		fi
	fi

	if [ "$SKY130_ZEROAREA" -eq 1 ]; then
		if [ ! -f "$RESDIR/$CELL_NAME.klayout.drc.zeroarea.xml" ]; then
			echo "[ERROR] KLayout DRC produced no report, see the matching .log in <$RESDIR>!"
			exit $ERR_NO_OUTPUT
		fi
		ZEROAREA_ERRORS=$(grep -c "<item>" "$RESDIR/$CELL_NAME.klayout.drc.zeroarea.xml")
		if [ "$ZEROAREA_ERRORS" -ne 0 ]; then
			echo "[INFO] KLayout $ZEROAREA_ERRORS zero-area errors found! Check <$RESDIR/$CELL_NAME.klayout.drc.zeroarea.xml>!"
			DRC_CLEAN=0
		else
			echo "[INFO] KLayout zero-area DRC is clean!"
		fi
	fi
elif [ "$RUN_KLAYOUT" -eq 1 ]; then
	# gf180mcu/ihp/ics55/asap7/TR-1um write their .lyrdb report(s) into the run dir of each part (main, all, gf180, ics55, asap7 and tr1um use $KLAYOUT_RUNDIR, the other parts a subfolder of it). No report means the part failed (a DRC run with violations still writes one).
	# run_drc.py exits 1 for violations and for a crash alike, so the log decides. A crashed deck leaves a Python traceback in its log, a crashed table job of --mp > 1 leaves "generated an exception". Without IHP-Open-PDK#1411 (fixes #1056) run_drc.py judges the remaining reports alone and passes if they are clean, with it run_drc.py exits 1 and leaves the partial reports unmerged. A deck run directly with klayout -b ends its log with the KLayout exit status.
	for _part in $KLAYOUT_PARTS; do
		case "$_part" in
			main|all|gf180|ics55|asap7|tr1um)	_dir="$KLAYOUT_RUNDIR" ;;
			*)		_dir="$KLAYOUT_RUNDIR/$_part" ;;
		esac
		_log="$_dir/$CELL_NAME.drc.log"
		_failed=0
		find "$_dir" -maxdepth 1 -name '*.lyrdb' 2>/dev/null | grep -q . || _failed=1
		case "$_part" in
			gf180|maximal|ics55|asap7)	tail -n 1 "$_log" 2>/dev/null | grep -q "exit status: 0$" || _failed=1 ;;
			# the TR-1um deck exits 1 for violations and for an error alike, but prints its verdict only after all rules ran
			tr1um)	{ grep -q -E "^DRC (PASSED|FAILED):" "$_log" 2>/dev/null && ! grep -q "^ERROR:" "$_log"; } || _failed=1 ;;
			*)		grep -q -E "Traceback|generated an exception" "$_log" 2>/dev/null && _failed=1 ;;
		esac
		if [ "$_failed" -eq 1 ]; then
			echo "[ERROR] KLayout DRC run failed (part <$_part>), see <$_log>!"
			exit $ERR_NO_OUTPUT
		fi
	done
	JSON_REPORTS="$JSON_REPORTS
$(find "$KLAYOUT_RUNDIR" -name '*.lyrdb' | sort)"
	# one violation is one <item> in the report, regardless of its geometry type
	DRC_ERRORS=$(find "$KLAYOUT_RUNDIR" -name '*.lyrdb' -exec cat {} + 2>/dev/null | grep -c "<item>")
	if [ "$DRC_ERRORS" -ne 0 ]; then
		echo "[INFO] KLayout $DRC_ERRORS DRC errors found! Check <$KLAYOUT_RUNDIR>!"
		DRC_CLEAN=0
	else
		echo "[INFO] KLayout DRC is clean!"
	fi
fi

if [ "$RUN_GDSCHECK" -eq 1 ]; then
	# gdscheck (0.2.0 and newer) exits 0 clean, 2 on violations, 3 if rules went unchecked for lack of memory, and 1 if the run failed (e.g. topcell not found).
	# The report also lists the violations the PDK waives in qualified cells (IHP SRAM, gf180mcu IO), so it gives the counts but not the verdict.
	GDSCHECK_RPT="$GDSCHECK_RUNDIR/$CELL_NAME.lyrdb"
	if [ ! -f "$GDSCHECK_RPT" ]; then
		echo "[ERROR] gdscheck DRC run failed (no report produced), see <$GDSCHECK_RUNDIR/$CELL_NAME.drc.log>!"
		exit $ERR_NO_OUTPUT
	fi
	JSON_REPORTS="$JSON_REPORTS
$GDSCHECK_RPT"
	GDSCHECK_WAIVED=$(grep -c "<tags>waived</tags>" "$GDSCHECK_RPT")
	case "$GDSCHECK_RC" in
		0)
			echo "[INFO] gdscheck DRC is clean!"
			if [ "$GDSCHECK_WAIVED" -ne 0 ]; then
				echo "[INFO] gdscheck reports $GDSCHECK_WAIVED waived violations in <$GDSCHECK_RPT>."
			fi
			;;
		2)
			DRC_ERRORS=$(($(grep -c "<item>" "$GDSCHECK_RPT") - GDSCHECK_WAIVED))
			echo "[INFO] gdscheck $DRC_ERRORS DRC errors found! Check <$GDSCHECK_RPT>!"
			DRC_CLEAN=0
			;;
		3)
			echo "[ERROR] gdscheck DRC is incomplete, rules were not checked for lack of memory, see <$GDSCHECK_RUNDIR/$CELL_NAME.drc.log>!"
			exit $ERR_NO_OUTPUT
			;;
		*)
			echo "[ERROR] gdscheck DRC run failed (exit code $GDSCHECK_RC), see <$GDSCHECK_RUNDIR/$CELL_NAME.drc.log>!"
			exit $ERR_NO_OUTPUT
			;;
	esac
fi

if [ "$RUN_DAVINCI" -eq 1 ]; then
	# the deck exits 0 clean and 1 for violations, but also 1 for an input or setup error, so only its verdict line in the log tells the two apart. Any other code is a failed run.
	DAVINCI_LOG="$DAVINCI_RUNDIR/$CELL_NAME.drc.log"
	# DaVinci writes several items per line, so count the matches and not the lines
	DRC_ERRORS=$(find "$DAVINCI_RUNDIR" -name '*.lyrdb' -exec cat {} + 2>/dev/null | grep -o "<item>" | wc -l)
	if [ "$DAVINCI_RC" -eq 0 ] && [ "$DRC_ERRORS" -eq 0 ] && grep -q "Davinci DRC Check Passed" "$DAVINCI_LOG"; then
		echo "[INFO] DaVinci DRC is clean!"
	elif [ "$DAVINCI_RC" -eq 1 ] && [ "$DRC_ERRORS" -ne 0 ] && grep -q "Davinci DRC Check Failed: Violations" "$DAVINCI_LOG"; then
		echo "[INFO] DaVinci $DRC_ERRORS DRC errors found! Check <$DAVINCI_RUNDIR>!"
		DRC_CLEAN=0
	else
		echo "[ERROR] DaVinci DRC run failed (exit code $DAVINCI_RC), see <$DAVINCI_LOG>!"
		exit $ERR_NO_OUTPUT
	fi
	JSON_REPORTS="$JSON_REPORTS
$(find "$DAVINCI_RUNDIR" -name '*.lyrdb' | sort)"
fi

[ "$JSON" -eq 1 ] && json_result "$CELL_LAY_GIVEN"

echo "---"

if [ "$DRC_CLEAN" -eq 1 ]; then
	echo "CONGRATULATIONS! No DRC errors in <$CELL_NAME> found!"
	cat <<'EOF'
      .-"""""-.
    .'  _   _  '.
   /   (o) (o)   \
  |       <       |
  |    \_____/    |
   \             /
    '.         .'
      '-.....-'
EOF
	echo "---"
else
	echo "DRC ERRORS FOUND! Please check the output files!"
	cat <<'EOF'
      .-"""""-.
    .'  _   _  '.
   /   (o) (o)   \
  |       <       |
  |     _____     |
   \             /
    '.         .'
      '-.....-'
EOF
	echo "---"
	exit $ERR_DRC
fi
echo "[DONE] Bye!"
