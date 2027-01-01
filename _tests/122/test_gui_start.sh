#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that the GUI programs which no other test starts open their main window on a virtual display: door, kactus2, qucs-s, surfer and xcircuit.
# A missing library or Qt plugin stops them before that.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
TEST_NAME="GUI programs open a window"
WORKDIR=${RUNS_DIR}/${RAND}/122
mkdir -p "$WORKDIR" && cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1, see <$WORKDIR>."
    ERROR=1
}

ok() {
    [ "$DEBUG" = 1 ] && echo "[INFO] $1"
    return 0
}


# Programs write their settings below HOME
export HOME=$WORKDIR/home
mkdir -p "$HOME"

# opens <window name or class> <command>: started on a display of its own, checked until a mapped window larger than 100 x 100 appears (up to 60 s)
# shellcheck disable=SC2016
opens() {
    local name=$1 command=$2
    if timeout -k 5 90 xvfb-run -a -s "-screen 0 1280x1024x24" bash -c '
        "$2" > "$3" 2>&1 &
        pid=$!
        for _ in $(seq 60); do
            if xwininfo -root -tree 2> /dev/null | grep -i "$1" | grep -qE " [0-9]{3,}x[0-9]{3,}\+"; then
                kill -9 $pid
                exit 0
            fi
            kill -0 $pid 2> /dev/null || exit 1
            sleep 1
        done
        kill -9 $pid
        exit 1' _ "$name" "$command" "$WORKDIR/$command.log"; then
        ok "$command"
    else
        fail "$command does not open a window"
    fi
}

opens door door
opens kactus2 kactus2
opens qucs-s qucs-s
opens surfer surfer
opens xcircuit xcircuit

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <$TEST_NAME> FAILED."
    exit 1
else
    echo "[INFO] Test <$TEST_NAME> passed."
    exit 0
fi
