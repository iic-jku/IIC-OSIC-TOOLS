#!/bin/bash
# SPDX-FileCopyrightText: 2026 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sak-open.py starts at most one viewer per file: a click on a file
# whose viewer still runs starts no second one, also through a symlink, and a
# click after the viewer exited opens the file again.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/70
SAK_OPEN=${SAK_OPEN:-/foss/tools/sak/sak-open.py}

mkdir -p "$WORKDIR/design"
echo "dummy" > "$WORKDIR/design/a.gds"
ln -sf a.gds "$WORKDIR/design/link.gds"

# A display of our own: $DISPLAY is empty in the test container.
exec 3> "$WORKDIR/display"
Xvfb -displayfd 3 -screen 0 1280x1024x24 > "$WORKDIR/xvfb.log" 2>&1 &
XVFB_PID=$!
exec 3>&-
for _ in $(seq 1 50); do
    [ -s "$WORKDIR/display" ] && break
    sleep 0.1
done
export DISPLAY=":$(head -1 "$WORKDIR/display")"

ERROR=0
timeout 60 python3 - "$SAK_OPEN" "$WORKDIR" "$RAND" > "$WORKDIR/check.log" 2>&1 << 'EOF' || ERROR=1
import importlib.util, os, subprocess, sys, time
from pathlib import Path

sak_open, workdir, rand = sys.argv[1], Path(sys.argv[2]), sys.argv[3]
spec = importlib.util.spec_from_file_location("sak_open", sak_open)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# A viewer that only waits, named so that its processes can be counted.
marker = f"sak_open_viewer_{rand}"
os.environ["SAK_OPEN_GDS"] = f"sh -c 'sleep 60' {marker}"

def viewers():
    out = subprocess.run(["pgrep", "-f", marker], capture_output=True, text=True).stdout
    return len(out.split())

root = workdir / "design"
app = mod.Launcher(root, set(), set(mod.VIEWERS), refresh=0)
failed = []

def check(name, ok, detail=""):
    print(("ok    " if ok else "FAIL  ") + name + (f"   ({detail})" if detail else ""))
    if not ok:
        failed.append(name)

try:
    check("gvim stays in the started process",
          mod.VIEWERS[".v"]["cmd"][:2] == ["gvim", "-f"], mod.VIEWERS[".v"]["cmd"])
    app.open(root / "a.gds")
    time.sleep(0.5)
    check("first click starts the viewer", viewers() == 1, f"{viewers()} running")
    app.open(root / "a.gds")
    time.sleep(0.5)
    status = app.status_var.get()
    check("second click starts no second viewer", viewers() == 1, f"{viewers()} running")
    check("second click reports the file open", "already open" in status, status)
    app.open(root / "link.gds")
    time.sleep(0.5)
    check("click through a symlink starts no second viewer", viewers() == 1,
          f"{viewers()} running")
    subprocess.run(["pkill", "-f", marker])
    time.sleep(0.5)
    app.open(root / "a.gds")
    time.sleep(0.5)
    check("click after the viewer exited opens it again", viewers() == 1,
          f"{viewers()} running")
finally:
    subprocess.run(["pkill", "-f", marker])

sys.exit(1 if failed else 0)
EOF

kill "$XVFB_PID" 2> /dev/null

if [ $ERROR -eq 1 ] || [ "$DEBUG" = 1 ]; then
    cat "$WORKDIR/check.log"
fi
if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-open one viewer per file> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-open one viewer per file> passed."
    exit 0
fi
