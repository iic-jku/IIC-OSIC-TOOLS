#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the PDK switch of sak-pdk-script.sh: status 0 and matching settings for
# every installed PDK, also with set -e, and status 1 with unchanged settings
# for a missing PDK or an unknown standard cell library.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/100
DEBUG=${DEBUG:-0}
ERROR=0

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

SCRIPT=$(command -v sak-pdk-script.sh) || { echo "[ERROR] sak-pdk-script.sh not found."; exit 1; }
export SCRIPT PDK_ROOT="${PDK_ROOT:-/foss/pdks}"

# Run the bash code $1 in a shell of its own, without an inherited selection
run() {
    env -u PDK -u PDKPATH -u STD_CELL_LIBRARY -u SPICE_USERINIT_DIR -u KLAYOUT_PATH -u GF_PDK_OPTION bash -c "$1" 2>> stderr.log
}
# shellcheck disable=SC2016
SHOW='echo "$PDK|$PDKPATH|$STD_CELL_LIBRARY|${SPICE_USERINIT_DIR-unset}|${GF_PDK_OPTION-unset}"'

for DIR in "$PDK_ROOT"/*/libs.tech; do
    P=$(basename "$(dirname "$DIR")")
    SPICE=$PDK_ROOT/$P/libs.tech/ngspice
    GF="unset"
    case "$P" in
        gf180mcu?) GF=${P#gf180mcu} ;;
        ics55|nangate45) SPICE="unset" ;;
    esac
    OUT=$(run "set -eu; source \"\$SCRIPT\" $P > /dev/null; $SHOW") || fail "Switching to $P stops a shell with set -eu."
    case "$OUT" in
        "$P|$PDK_ROOT/$P|"?*"|$SPICE|$GF") ;;
        *) fail "Switching to $P gives $OUT." ;;
    esac
done

OUT=$(run "export SPICE_USERINIT_DIR=/old; source \"\$SCRIPT\" nangate45 > /dev/null; $SHOW")
[ "$OUT" = "nangate45|$PDK_ROOT/nangate45|NangateOpenCellLibrary|unset|unset" ] || fail "Switching to nangate45 gives $OUT."

# The option of gf180mcu must not stay with another PDK
OUT=$(run "source \"\$SCRIPT\" gf180mcuD > /dev/null; source \"\$SCRIPT\" sky130A > /dev/null; echo \$?; $SHOW")
[ "$OUT" = "0
sky130A|$PDK_ROOT/sky130A|sky130_fd_sc_hd|$PDK_ROOT/sky130A/libs.tech/ngspice|unset" ] || fail "Switching from gf180mcuD to sky130A gives $OUT."

# A library given by name is taken as it is
OUT=$(run "source \"\$SCRIPT\" sky130A my_lib > /dev/null; echo \$?; echo \$STD_CELL_LIBRARY")
[ "$OUT" = "0
my_lib" ] || fail "Selecting a library by name gives $OUT."

# A refused switch keeps the selection
mkdir -p pdks/unknown
ln -s "$PDK_ROOT/sky130A" pdks/sky130A
for ARGS in missing unknown "sky130A ''" "''"; do
    OUT=$(run "PDK_ROOT=$WORKDIR/pdks; source \"\$SCRIPT\" sky130A > /dev/null; A=\$($SHOW); source \"\$SCRIPT\" $ARGS > /dev/null; echo \$?; [ \"\$A\" = \"\$($SHOW)\" ] && echo same")
    [ "$OUT" = "1
same" ] || fail "sak-pdk $ARGS gives $OUT instead of status 1 and the same settings."
done

# The variables of the caller stay
# shellcheck disable=SC2016
OUT=$(run 'ERROR=1; source "$SCRIPT" sky130A > /dev/null; echo "$ERROR"')
[ "$OUT" = 1 ] || fail "The switch changes the variable ERROR of the caller."

if [ "$DEBUG" = 1 ]; then
    cat stderr.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-pdk> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-pdk> passed."
    exit 0
fi
