#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that a new layout in the KLayout GUI gets the technology of the active
# PDK, so that the PDK's PCell libraries appear in the Instance dialog. The
# image's klayoutrc names sg13g2, which no other PDK registers.
# The klayoutrc also sets the keys F9 to F12 for the DRC and LVS menu entries of
# both IHP PDKs, which have a menu of their own each.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/078
LOG=$WORKDIR/klayout_initial_technology.log

mkdir -p "$WORKDIR"
: > "$LOG"

# A display of our own: $DISPLAY is empty in the test container.
exec 3> "$WORKDIR/display"
Xvfb -displayfd 3 -screen 0 1280x1024x24 > "$WORKDIR/xvfb.log" 2>&1 &
XVFB_PID=$!
exec 3>&-
for _ in $(seq 1 50); do
    [ -s "$WORKDIR/display" ] && break
    sleep 0.1
done
DISPLAY=":$(head -1 "$WORKDIR/display")"
export DISPLAY

# PDK and the technology its new layouts must get.
for entry in sky130A:sky130A gf180mcuD:gf180mcu ihp-sg13g2:sg13g2 ihp-sg13cmos5l:sg13cmos5l asap7:asap7 ics55:ics55 nangate45:nangate45 TR-1um:TR-1um; do
    pdk=${entry%%:*}
    want=${entry#*:}
    # A copy of the image's klayoutrc, so the run does not rewrite the user's,
    # without the tip windows that would wait for a click.
    home=$WORKDIR/home_$pdk
    mkdir -p "$home"
    sed 's#</config>#<tip-window-hidden>hide-empty-layers=0,editor-mode=0</tip-window-hidden><full-hierarchy-new-cell>true</full-hierarchy-new-cell></config>#' \
        /headless/.klayout/klayoutrc > "$home/klayoutrc"
    out=$WORKDIR/tech_$pdk.txt
    rm -f "$out"
    (
        # shellcheck source=/dev/null
        source sak-pdk-script.sh "$pdk" > /dev/null
        cd "$WORKDIR" || exit 1
        # KLayout may crash on exit, the result is in $out already. "|| true"
        # keeps the crash message in $LOG, from this subshell.
        KLAYOUT_HOME=$home OUT=$out timeout -s KILL 90 klayout -e -rm "$DIR/new_layout_technology.py" || true
    ) >> "$LOG" 2>&1
    got=$(sed -n 1p "$out" 2> /dev/null)
    if [ "$got" = "$want" ]; then
        echo "[INFO] $pdk: new layout has technology <$got>." >> "$LOG"
    else
        echo "[ERROR] $pdk: new layout has technology <$got>, expected <$want>." >> "$LOG"
        ERROR=1
    fi
    [[ $pdk = ihp-* ]] || continue
    keys=$(sed -n 2p "$out" 2> /dev/null)
    if [ "$keys" = "F9 F10 F11 F12" ]; then
        echo "[INFO] $pdk: DRC, DRC options, LVS and LVS options have the keys <$keys>." >> "$LOG"
    else
        echo "[ERROR] $pdk: DRC, DRC options, LVS and LVS options have the keys <$keys>, expected <F9 F10 F11 F12>." >> "$LOG"
        ERROR=1
    fi
done

kill "$XVFB_PID" 2> /dev/null

if [ "${DEBUG:-0}" = "1" ]; then
    cat "$LOG"
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <KLayout initial technology of all PDKs> FAILED. Check the log file $LOG for details."
    exit 1
else
    echo "[INFO] Test <KLayout initial technology of all PDKs> passed."
    exit 0
fi
