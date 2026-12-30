#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the init process of the container (issue #623): tini starts the startup script,
# reaps orphaned processes, forwards SIGTERM and returns the exit status of the command.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DEBUG=${DEBUG:-0}
WORKDIR=${RUNS_DIR}/${RAND}/104
ENTRYPOINT=(/usr/bin/tini -s -- "${STARTUPDIR:-/dockerstartup}/scripts/ui_startup.sh")
FRESH=(env -u FOSS_INIT_DONE IIC_OSIC_TOOLS_QUIET=1)

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# The runner starts the container with the entrypoint of the image.
mapfile -d '' -t FIRST < /proc/1/cmdline
[ "${FIRST[*]:0:${#ENTRYPOINT[@]}}" = "${ENTRYPOINT[*]}" ] || fail "The container does not start with \"${ENTRYPOINT[*]}\", but with \"${FIRST[*]}\"."

"${FRESH[@]}" "${ENTRYPOINT[@]}" --skip bash -c 'exit 7' > status.log 2>&1
STATUS=$?
[ $STATUS -eq 7 ] || fail "The exit status of the command is $STATUS instead of 7."

# The inner shell ends at once and leaves its child behind. The runner is a shell and
# reaps orphans as well, so check that tini adopts this one.
# shellcheck disable=SC2016
"${FRESH[@]}" "${ENTRYPOINT[@]}" --skip bash -c 'bash -c "sleep 3 & echo \$! > orphan.pid"; touch ready; exec sleep 60' > orphan.log 2>&1 &
INIT_PID=$!
for _ in $(seq 100); do
    [ -e ready ] && break
    sleep 0.1
done
ORPHAN=$(cat orphan.pid 2> /dev/null)
if [ -z "$ORPHAN" ]; then
    fail "The command does not start: $(tail -n 1 orphan.log)"
else
    PARENT=$(awk '/^PPid:/ { print $2 }' "/proc/$ORPHAN/status" 2> /dev/null)
    [ "$PARENT" = "$INIT_PID" ] || fail "The parent of the orphan is process ${PARENT:-unknown} instead of tini ($INIT_PID)."
    sleep 4
    [ ! -e "/proc/$ORPHAN" ] || fail "The orphan is not reaped: $(grep State "/proc/$ORPHAN/status")"
fi

SECONDS=0
kill -TERM "$INIT_PID" 2> /dev/null
wait "$INIT_PID"
STATUS=$?
[ $STATUS -eq 143 ] || fail "The exit status after SIGTERM is $STATUS instead of 143."
[ $SECONDS -le 5 ] || fail "The command stops $SECONDS s after SIGTERM."

if [ "$DEBUG" = 1 ]; then
    echo "[INFO] First process: ${FIRST[*]}"
    cat ./*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <container init process> FAILED."
    exit 1
else
    echo "[INFO] Test <container init process> passed."
    exit 0
fi
