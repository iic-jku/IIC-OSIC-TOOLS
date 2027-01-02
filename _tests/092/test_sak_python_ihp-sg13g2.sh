#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-drc, sak-lvs and sak-pex give the same result as .sh command, as .py command and imported into a Python
# program. The checks themselves are covered by tests 023, 024 and 025, whose layouts are used here.
# Set SAK_DIR=<path> to test a not-yet-installed version of the scripts.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/092
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
SAK_DIR=${SAK_DIR:-$(dirname "$(command -v sak-drc.sh)")}

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null 2>&1

fail() {
    echo "[ERROR] $1"
    [ -n "$DEBUG" ] && cat out.txt
    ERROR=1
}

# check <name> <expected exit> <command...>
check() {
    local name=$1 want=$2 rc
    shift 2
    "$@" > out.txt 2>&1
    rc=$?
    [ $rc -eq "$want" ] || fail "$name: exit code $rc, expected $want"
}

CELL=sg13g2_inv_1
GOOD=$TESTS/024/ihp-sg13g2/$CELL.gds
BAD=$TESTS/024/ihp-sg13g2/drc_errors.gds
LVS=(-m -s "$TESTS/023/ihp-sg13g2/$CELL.spice" -l "$TESTS/023/ihp-sg13g2/$CELL.gds" -c "$CELL")

for ext in sh py; do
    check "sak-drc.$ext clean"          0 "$SAK_DIR/sak-drc.$ext" -m -w "$ext" "$GOOD"
    check "sak-drc.$ext errors"         1 "$SAK_DIR/sak-drc.$ext" -m -w "$ext" "$BAD"
    check "sak-drc.$ext missing layout" 2 "$SAK_DIR/sak-drc.$ext" nosuch
    check "sak-lvs.$ext match"          0 "$SAK_DIR/sak-lvs.$ext" "${LVS[@]}" -w "$ext"
    check "sak-lvs.$ext unknown option" 3 "$SAK_DIR/sak-lvs.$ext" --nosuch
    check "sak-pex.$ext netlist"        0 "$SAK_DIR/sak-pex.$ext" -m 1 -w "$ext" "$GOOD"
    check "sak-pex.$ext usage"          0 "$SAK_DIR/sak-pex.$ext" --help
    grep -q "Usage: $SAK_DIR/sak-pex.$ext " out.txt || fail "sak-pex.$ext --help does not name the command as called"
done
for ext in sh py; do
    grep -qi "^\.subckt $CELL " "$ext/$CELL.pex.spice" && grep -q '^X' "$ext/$CELL.pex.spice" || fail "sak-pex.$ext wrote no netlist of $CELL"
done

# json <name> <expected exit> <expected status> <command...>: stdout holds one JSON object
json() {
    local name=$1 want=$2 status=$3 rc
    shift 3
    "$@" > out.txt 2> err.txt
    rc=$?
    [ $rc -eq "$want" ] || fail "$name: exit code $rc, expected $want"
    /usr/bin/python3 -c 'import json, sys; sys.exit(json.load(open("out.txt"))["status"] != sys.argv[1])' "$status" || fail "$name: no JSON object with status $status"
}
json "sak-drc.sh --json clean"           0 clean    "$SAK_DIR/sak-drc.sh" --json -m -w json "$GOOD"
json "sak-drc.sh --json KLayout errors"  1 findings "$SAK_DIR/sak-drc.sh" --json -k -w json "$BAD"
json "sak-lvs.sh --json KLayout match"   0 clean    "$SAK_DIR/sak-lvs.sh" --json -k -s "$TESTS/023/ihp-sg13g2/$CELL.cdl" "${LVS[@]:3}" -w json
json "sak-drc.sh --json missing layout"  2 error    "$SAK_DIR/sak-drc.sh" --json nosuch

# another Python first in PATH (a virtual environment) must not run the scripts, since PYTHONPATH holds the library of the image's Python
mkdir -p venv && printf '#!/bin/sh\nexit 1\n' > venv/python3 && chmod +x venv/python3
for ext in sh py; do
    check "sak-drc.$ext with another Python" 0 env PATH="$WORKDIR/venv:$PATH" "$SAK_DIR/sak-drc.$ext" -m -w venv_out "$GOOD"
    check "sak-lvs.$ext with another Python" 0 env PATH="$WORKDIR/venv:$PATH" "$SAK_DIR/sak-lvs.$ext" "${LVS[@]}" -w venv_out
    check "sak-pex.$ext with another Python" 0 env PATH="$WORKDIR/venv:$PATH" "$SAK_DIR/sak-pex.$ext" -m 1 -w venv_out "$GOOD"
done
check "sak-drc.sh with PYTHONSAFEPATH"  0 env -u PYTHONPATH PYTHONSAFEPATH=1 "$SAK_DIR/sak-drc.sh" -m -w safe "$GOOD"
check "sak-drc.sh with stderr closed"   0 bash -c '"$@" 2>&-' - "$SAK_DIR/sak-drc.sh" -m -w closed "$GOOD"
check "sak-drc.sh with stdout closed"   0 bash -c '"$@" >&-' - "$SAK_DIR/sak-drc.sh" -m -w closed "$GOOD"
# modules that cannot be loaded are a run without a result, exit 1 would read as findings
mkdir -p broken_sak && cp "$SAK_DIR"/sak-{drc,lvs}.{sh,py} broken_sak/
json "sak-drc.sh without its modules"    7 error env -u PYTHONPATH broken_sak/sak-drc.sh --json -m "$GOOD"
json "sak-lvs.sh without its modules"    5 error env -u PYTHONPATH broken_sak/sak-lvs.sh --json -m "$GOOD"

for tool in drc lvs pex; do
    check "sak-$tool.sh with an empty -w" 3 "$SAK_DIR/sak-$tool.sh" -w "" "$GOOD"
done
# Magic reads a range backwards as well, and a backslash in a set as a character: both patterns match the top cell, whose DRC would read clean
for pattern in '[z-a]rc_errors' '[c\-e]rc_errors'; do
    check "sak-drc.sh -f $pattern"         3 "$SAK_DIR/sak-drc.sh" -m -f "$pattern" -w glob "$BAD"
done

# a signal to the command alone also ends the tool, here KLayout started by run_drc.py or run_lvs.py, and leaves no temporary file
mkdir -p slow && cat > slow/klayout <<'EOF'
#!/bin/sh
[ "$1" = "-v" ] && { echo "KLayout 0.30.5"; exit 0; }
# kpex gets a folder for its files
while [ $# -gt 0 ]; do
    [ "$1" = "--out-dir" ] && mkdir -p "$2" && touch "$2/file"
    shift
done
echo $$ > "$TOOL_PID"
# as KLayout in a long operation, which handles a signal only after it
[ -n "$TOOL_DEAF" ] && trap '' TERM
exec sleep 120
EOF
chmod +x slow/klayout
cp slow/klayout slow/magic
cp slow/klayout slow/kpex
gzip -c "$GOOD" > "slow/$CELL.gds.gz"
# the line State of a process, a zombie that nobody reaps in a container without an init process has ended as well
running() {
    grep -q '^State:[[:space:]]*[^Z[:space:]]' "/proc/$1/status" 2> /dev/null
}
# interrupt <signal> <expected exit> <command...>
interrupt() {
    local sig=$1 want=$2 pid rc name
    shift 2
    name="SIG$sig to $(basename "$1") $2"
    rm -rf slow_out slow/pid
    # a background command ignores SIGINT, env takes that back
    TOOL_PID=$WORKDIR/slow/pid PATH="$WORKDIR/slow:$PATH" env --default-signal=INT "$@" > out.txt 2>&1 &
    pid=$!
    for _ in $(seq 60); do [ -s slow/pid ] && break; sleep 0.5; done
    if [ ! -s slow/pid ]; then
        fail "$name: the tool did not start"
        kill $pid
        return
    fi
    kill "-$sig" $pid
    # without the message of bash about the signal
    wait $pid 2> /dev/null
    rc=$?
    [ $rc -eq "$want" ] || fail "$name: exit code $rc, expected $want"
    sleep 0.5
    if running "$(cat slow/pid)"; then
        fail "$name leaves the tool running"
        kill "$(cat slow/pid)"
    fi
    find slow_out -name '*tmp*' | grep -q . && fail "$name leaves $(find slow_out -name '*tmp*' | tr '\n' ' ')"
}
GZ=$WORKDIR/slow/$CELL.gds.gz
for sig in INT:130 TERM:143 HUP:129; do
    interrupt "${sig%:*}" "${sig#*:}" "$SAK_DIR/sak-drc.sh" -k -w slow_out "$GZ"
done
TOOL_DEAF=1 interrupt TERM 143 "$SAK_DIR/sak-drc.sh" -k -w slow_out "$GZ"
interrupt TERM 143 "$SAK_DIR/sak-lvs.sh" -k -w slow_out -s "$TESTS/023/ihp-sg13g2/$CELL.cdl" -l "$GZ" -c "$CELL"
interrupt TERM 143 "$SAK_DIR/sak-pex.sh" -m 1 -w slow_out "$GZ"
interrupt TERM 143 "$SAK_DIR/sak-pex.sh" -k -w slow_out "$GZ"
interrupt INT 130 "$SAK_DIR/sak-pex.sh" -k -d -w slow_out "$GZ"
# nohup ignores SIGHUP, so the run goes on until SIGTERM
rm -rf slow_out slow/pid
TOOL_PID=$WORKDIR/slow/pid PATH="$WORKDIR/slow:$PATH" nohup "$SAK_DIR/sak-drc.sh" -k -w slow_out "$GZ" > out.txt 2>&1 &
pid=$!
for _ in $(seq 60); do [ -s slow/pid ] && break; sleep 0.5; done
if [ -s slow/pid ]; then
    kill -HUP $pid
    sleep 0.5
    running $pid || fail "SIGHUP ends sak-drc.sh under nohup"
else
    fail "sak-drc.sh -k under nohup did not start KLayout"
fi
kill $pid
wait $pid 2> /dev/null
# an engine that cannot start ends the run, and with it the engines started before
rm -f slow/pid
cat > no_engine.py <<'EOF'
import os
import sys
import time

import sak_common
import sak_drc


def no_start(_drc):
    """Fail after Magic has started."""
    while not os.path.exists(os.environ["TOOL_PID"]):
        time.sleep(0.1)
    sak_common.error(sak_drc.ERR_NO_OUTPUT, "no KLayout")


sak_drc.Drc.start_klayout = no_start
try:
    sak_drc.run(["-b", "-w", "slow_out", sys.argv[1]])
except sak_common.SakError as exc:
    sys.exit(exc.code)
EOF
check "an engine that cannot start" 7 env TOOL_PID="$WORKDIR/slow/pid" PATH="$WORKDIR/slow:$PATH" PYTHONPATH="$SAK_DIR:$PYTHONPATH" timeout 60 python3 no_engine.py "$GZ"
if running "$(cat slow/pid)"; then
    fail "an engine that cannot start leaves Magic running"
    kill "$(cat slow/pid)"
fi

# a tool that cannot be executed is a failed run, exit 1 would read as DRC errors
mkdir -p bin && printf '\177ELF' > bin/magic && chmod +x bin/magic
check "sak-drc.sh with a broken Magic" 7 env PATH="$WORKDIR/bin:/usr/bin:/bin" "$SAK_DIR/sak-drc.sh" -m -w broken "$GOOD"

cat > use_sak.py <<'EOF'
import contextlib
import io
import os
import sys

import sak_drc
import sak_lvs
import sak_pex
from sak_common import SakError

good, bad, *lvs = sys.argv[1:]
text = io.StringIO()
with contextlib.redirect_stdout(text):
    first = sak_drc.run(["-d", "-m", "-w", "api", good])
    length = len(text.getvalue())
    second = sak_drc.run(["-m", "-w", "api", bad])
    match = sak_lvs.run([*lvs, "-w", "api"])
    netlist = sak_pex.run(["-d", "-m", "1", "-w", "api", good])
assert first.clean and os.path.isfile(first.reports[0]), first
assert not second.clean and second.cell == "drc_errors", second
assert "flag -m is set" in text.getvalue()[:length], "no debug messages"
assert "flag -m is set" not in text.getvalue()[length:].split("Running PEX")[0].split("DEBUG")[0], "-d leaks into the next run"
assert match.clean, match
assert os.path.isfile(netlist), netlist
for args, code in ((["nosuch"], 2), (["--nosuch"], 3), ([], 3), (["-m", "-w", "/proc/nosuch", good], 7)):
    try:
        sak_drc.run(args)
    except SakError as exc:
        assert exc.code == code and str(exc), (args, exc.code)
    else:
        raise AssertionError(f"no SakError for {args}")
EOF
# in an installed image the modules have to be found through the PYTHONPATH of the image
[ "$SAK_DIR" = "$SAK" ] || export PYTHONPATH="$SAK_DIR:$PYTHONPATH"
check "import into a Python program" 0 python3 use_sak.py "$GOOD" "$BAD" "${LVS[@]}"

if [ $ERROR -eq 0 ]; then
    echo "[INFO] Test <SAK DRC, LVS and PEX from the shell and from Python> passed."
    exit 0
else
    echo "[ERROR] Test <SAK DRC, LVS and PEX from the shell and from Python> FAILED."
    exit 1
fi
