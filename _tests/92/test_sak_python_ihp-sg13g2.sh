#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-drc, sak-lvs and sak-pex give the same result as .sh command, as .py command and imported into a Python
# program. The checks themselves are covered by tests 23, 24 and 25, whose layouts are used here.
# Set SAK_DIR=<path> to test a not-yet-installed version of the scripts.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/92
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
GOOD=$TESTS/24/ihp-sg13g2/$CELL.gds
BAD=$TESTS/24/ihp-sg13g2/drc_errors.gds
LVS=(-m -s "$TESTS/23/ihp-sg13g2/$CELL.spice" -l "$TESTS/23/ihp-sg13g2/$CELL.gds" -c "$CELL")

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
cmp <(tail -n +2 "sh/$CELL.pex.spice" | grep -v '^\*') <(tail -n +2 "py/$CELL.pex.spice" | grep -v '^\*') || fail "sak-pex.sh and sak-pex.py differ"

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
for args, code in ((["nosuch"], 2), (["--nosuch"], 3), ([], 3)):
    try:
        sak_drc.run(args)
    except SakError as exc:
        assert exc.code == code and str(exc), (args, exc.code)
    else:
        raise AssertionError(f"no SakError for {args}")
EOF
# in an installed image the modules have to be found through the Python paths of the image
[ "$SAK_DIR" = "$SAK" ] || export PYTHONPATH="$SAK_DIR${PYTHONPATH:+:$PYTHONPATH}"
check "import into a Python program" 0 python3 use_sak.py "$GOOD" "$BAD" "${LVS[@]}"

if [ $ERROR -eq 0 ]; then
    echo "[INFO] Test <SAK DRC, LVS and PEX from the shell and from Python> passed."
    exit 0
else
    echo "[ERROR] Test <SAK DRC, LVS and PEX from the shell and from Python> FAILED."
    exit 1
fi
