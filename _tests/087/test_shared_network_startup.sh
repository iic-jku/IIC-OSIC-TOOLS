#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the entrypoint for containers that share the network of the host and have a read-only root filesystem (enroot):
# two VNC sessions side by side, localhost-only ports, the JupyterLab token, a command without --skip and an unwritable home.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/087
STARTUP=${STARTUPDIR:-/dockerstartup}/scripts/ui_startup.sh
PORT=$((20000 + RANDOM % 10000))
PIDS=()

mkdir -p "$WORKDIR"

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# Each session runs in its own process group, so that all its processes can be stopped together.
cleanup() {
    local pid
    for pid in "${PIDS[@]}"; do
        kill -TERM -- "-$pid" 2> /dev/null
    done
    pkill -f "Xtigervnc .*$WORKDIR" 2> /dev/null
    return 0
}
trap cleanup EXIT

# Environment of a fresh container
FRESH=(env -u FOSS_INIT_DONE -u DISPLAY -u IIC_OSIC_TOOLS_QUIET XKB_KEYBOARD_LAYOUT=us)

# Wait up to 20 s for an HTTP answer and print its status
http_status() {
    local status=000
    for _ in $(seq 40); do
        status=$(curl -s -o /dev/null -w '%{http_code}' "$1")
        [ "$status" != 000 ] && break
        sleep 0.5
    done
    echo "$status"
}

# True if all listeners of port $1 are bound to the loopback address
only_localhost() {
    local addr
    addr=$(ss -Hltn "sport = :$1" | awk '{print $4}')
    [ -n "$addr" ] && ! echo "$addr" | grep -qvE '^(127\.0\.0\.1|\[::1\]):'
}

# A command does not need --skip, an unknown option is still an error
"${FRESH[@]}" "$STARTUP" bash -c 'command -v klayout' > "$WORKDIR/command.log" 2>&1 || fail "A command without --skip does not run."
"${FRESH[@]}" "$STARTUP" --unknown > "$WORKDIR/unknown.log" 2>&1 && fail "An unknown option is accepted."

# start_enroot.sh passes both variables if IIC_OSIC_TOOLS_QUIET is set
"${FRESH[@]}" IIC_OSIC_TOOLS_QUIET=1 IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER=1 "$STARTUP" --skip true > "$WORKDIR/quiet.log" 2>&1 || fail "The entrypoint stops with IIC_OSIC_TOOLS_QUIET and IIC_OSIC_TOOLS_DISABLE_NSSWRAPPER."

# /sys is mounted read-only, for root as well
"${FRESH[@]}" HOME=/sys "$STARTUP" --vnc --wait > "$WORKDIR/home.log" 2>&1 && fail "VNC starts without a writable home."
grep -q "home directory /sys is not writable" "$WORKDIR/home.log" || fail "No message about the unwritable home."

# Start two sessions one after the other. Both select their display and VNC port.
DISPLAYS=()
for i in 1 2; do
    mkdir -p "$WORKDIR/home$i"
    setsid "${FRESH[@]}" HOME="$WORKDIR/home$i" IIC_OSIC_TOOLS_LOCALHOST_ONLY=1 NO_VNC_PORT=$((PORT + i)) \
        "$STARTUP" --wait > "$WORKDIR/vnc$i.log" 2>&1 &
    PIDS+=($!)
    [ "$(http_status "http://localhost:$((PORT + i))/vnc.html")" = 200 ] || fail "noVNC of session $i does not answer."
    for _ in $(seq 40); do
        grep -q "X server is ready" "$WORKDIR/vnc$i.log" && break
        sleep 0.5
    done
    num=$(sed -n 's/.*started on DISPLAY= :\([0-9]*\).*/\1/p' "$WORKDIR/vnc$i.log")
    DISPLAYS+=("$num")
    grep -q "X server is ready" "$WORKDIR/vnc$i.log" || fail "The X server of session $i does not start."
    grep -q "proxying from .*:$((PORT + i)) to localhost:$((5900 + num))" "$WORKDIR/vnc$i.log" || fail "noVNC of session $i does not connect to its own VNC server."
    only_localhost $((5900 + num)) || fail "The VNC port of session $i is open to the network."
    only_localhost $((PORT + i)) || fail "The noVNC port of session $i is open to the network."
done
[ "${DISPLAYS[0]}" != "${DISPLAYS[1]}" ] || fail "Both sessions use display :${DISPLAYS[0]}."
kill -0 "${PIDS[0]}" 2> /dev/null || fail "The first session ended when the second one started."

# JupyterLab uses the configuration of the image and asks for the token
JUPYTER_CONFIG_DIR=/headless/.jupyter IIC_OSIC_TOOLS_LOCALHOST_ONLY=1 JUPYTER_TOKEN=test87 HOME="$WORKDIR/home1" \
    setsid jupyter lab --allow-root --no-browser --port=$((PORT + 3)) --ServerApp.port_retries=0 > "$WORKDIR/jupyter.log" 2>&1 &
PIDS+=($!)
URL=http://localhost:$((PORT + 3))/api/contents
status=$(http_status "$URL")
[ "$status" = 403 ] || fail "JupyterLab answers $status without the token, expected 403."
status=$(http_status "$URL?token=test87")
[ "$status" = 200 ] || fail "JupyterLab answers $status with the token, expected 200."
only_localhost $((PORT + 3)) || fail "The JupyterLab port is open to the network."

if [ $ERROR -eq 1 ]; then
    [ -n "${DEBUG}" ] && tail -n 30 "$WORKDIR"/*.log
    echo "[ERROR] Test <startup on a shared network> FAILED."
    exit 1
else
    echo "[INFO] Test <startup on a shared network> passed."
    exit 0
fi
