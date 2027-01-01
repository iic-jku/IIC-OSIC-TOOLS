#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sak-open.py starts at most one viewer per file: a click on a file
# whose viewer still runs starts no second one, also through a symlink, and
# raises that viewer's window. gvim stays in the process sak-open started, "Open
# new copy" starts a second viewer, and a click after the viewer exited opens
# the file again.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/070
SAK_OPEN=${SAK_OPEN:-/foss/tools/sak/sak-open.py}

mkdir -p "$WORKDIR/design" "$WORKDIR/bin"
echo "dummy" > "$WORKDIR/design/a.gds"
echo "module a; endmodule" > "$WORKDIR/design/a.v"
ln -sf a.gds "$WORKDIR/design/link.gds"

# A stand-in for wmctrl, as the test container runs no window manager. It lists
# each test viewer twice, first as a window of another host with the same PID,
# and logs the window it is asked to activate.
MARKER="sak_open_viewer_${RAND}"
cat > "$WORKDIR/bin/wmctrl" << EOF
#!/bin/sh
if [ "\$1" = -lp ]; then
    for p in \$(pgrep -f $MARKER); do
        echo "0x0000dead  0 \$p otherhost foreign window"
        echo "0x0000abcd  0 \$p \$(cat /proc/sys/kernel/hostname) viewer"
    done
elif [ "\$1" = -i ] && [ "\$2" = -a ]; then
    echo "\$3" >> "$WORKDIR/raised"
fi
EOF
chmod 755 "$WORKDIR/bin/wmctrl"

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
import importlib.util, os, shlex, subprocess, sys, time
from pathlib import Path

# The marker is built here, so that this process does not carry it in its
# arguments and count as a viewer.
sak_open, workdir, marker = sys.argv[1], Path(sys.argv[2]), "sak_open_viewer_" + sys.argv[3]
spec = importlib.util.spec_from_file_location("sak_open", sak_open)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# A viewer that only waits, one process named so that it can be counted.
os.environ["SAK_OPEN_GDS"] = shlex.join(["python3", "-c", "import time; time.sleep(60)", marker])
os.environ.pop("SAK_OPEN_V", None)
os.environ["PATH"] = f"{workdir / 'bin'}:{os.environ['PATH']}"

def viewers():
    out = subprocess.run(["pgrep", "-f", marker], capture_output=True, text=True).stdout
    return len(out.split())

def gvims_in(directory):
    found = []
    for entry in Path("/proc").iterdir():
        try:
            if (entry / "comm").read_text(encoding="utf-8").strip() == "gvim" \
                    and Path(os.readlink(entry / "cwd")) == directory:
                found.append(int(entry.name))
        except (OSError, ValueError):
            pass
    return found

root = (workdir / "design").resolve()
raised = workdir / "raised"
app = mod.Launcher(root, set(), set(mod.VIEWERS), refresh=0)
failed = []

def check(name, ok, detail=""):
    print(("ok    " if ok else "FAIL  ") + name + (f"   ({detail})" if detail else ""))
    if not ok:
        failed.append(name)

try:
    app.open(root / "a.v")
    gvim = app.procs[-1]
    time.sleep(3)
    check("gvim stays in the started process", gvim.poll() is None, f"exit {gvim.poll()}")

    app.open(root / "a.gds")
    time.sleep(0.5)
    check("first click starts the viewer", viewers() == 1, f"{viewers()} running")
    app.open(root / "a.gds")
    time.sleep(0.5)
    status = app.status_var.get()
    check("second click starts no second viewer", viewers() == 1, f"{viewers()} running")
    check("second click reports the file open", "already open" in status, status)
    activated = raised.read_text(encoding="utf-8").split() if raised.exists() else []
    check("second click raises the viewer's window of this host",
          activated == ["0x0000abcd"] and "window not found" not in status, activated)
    app.open(root / "link.gds")
    time.sleep(0.5)
    check("click through a symlink starts no second viewer", viewers() == 1,
          f"{viewers()} running")
    try:
        app.open(root / "a.gds", again=True)
    except TypeError as exc:
        print(exc)
    time.sleep(0.5)
    check("open new copy starts a second viewer", viewers() == 2, f"{viewers()} running")
    subprocess.run(["pkill", "-f", marker])
    time.sleep(0.5)
    app.open(root / "a.gds")
    time.sleep(0.5)
    check("click after the viewer exited opens it again", viewers() == 1,
          f"{viewers()} running")
finally:
    subprocess.run(["pkill", "-f", marker])
    for pid in gvims_in(root):
        os.kill(pid, 9)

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
