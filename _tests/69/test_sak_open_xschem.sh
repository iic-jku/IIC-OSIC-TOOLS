#!/bin/bash
# SPDX-FileCopyrightText: 2026 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that a click in sak-open.py on a schematic already open in its shared
# xschem switches to that tab without a dialog, and that the instance keeps
# answering. load_new_window showed an "already open" warning there, and a
# remote command waiting in a dialog leaves xschem without `puts`.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/69
SAK_OPEN=${SAK_OPEN:-/foss/tools/sak/sak-open.py}

mkdir -p "$WORKDIR/design"
for cell in a b; do
    printf 'v {xschem version=3.4.5 file_version=1.2}\nG {}\nK {}\nV {}\nS {}\nE {}\n' > "$WORKDIR/design/$cell.sch"
done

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
timeout 120 python3 - "$SAK_OPEN" "$WORKDIR" > "$WORKDIR/check.log" 2>&1 << 'EOF' || ERROR=1
import importlib.util, os, shlex, socket, sys, time
from pathlib import Path

sak_open, workdir = sys.argv[1], Path(sys.argv[2])
spec = importlib.util.spec_from_file_location("sak_open", sak_open)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# Background errors go to a file, written with `chan puts`, which still works
# when `puts` is gone.
bglog = workdir / "bgerror.log"
os.environ["SAK_OPEN_SCH"] = shlex.join([
    "xschem", "--command",
    "proc bgerror {m} {set f [open %s a]; chan puts $f $m; close $f}" % bglog,
])

def query(port, cmd, wait=5.0):
    """The result of `cmd`, without the half-close that breaks xschem."""
    with socket.create_connection(("127.0.0.1", port), timeout=wait) as sock:
        sock.sendall(cmd.encode() + b"\n")
        reply = b""
        while chunk := sock.recv(4096):
            reply += chunk
    return reply.decode().strip()

root = workdir / "design"
a, b = root / "a.sch", root / "b.sch"
app = mod.Launcher(root, set(), set(mod.VIEWERS), refresh=0)
failed = []

def check(name, ok, detail=""):
    print(("ok    " if ok else "FAIL  ") + name + (f"   ({detail})" if detail else ""))
    if not ok:
        failed.append(name)

def state(port):
    return query(port,
        "list [expr {[llength [xschem tab_list]] / 2}] "
        "[file tail [xschem get schname]] "
        "[llength [lsearch -all [winfo children .] *messagebox*]]").split()

app.open(a)
port = app.xschem_groups[root]["port"]
deadline = time.monotonic() + 30
while True:
    try:
        query(port, "list")
        break
    except OSError:
        if time.monotonic() > deadline:
            sys.exit("xschem did not start listening")
        time.sleep(0.3)

try:
    app.open(b)
    check("second file opens as a new tab", state(port) == ["2", "b.sch", "0"], state(port))
    app.open(a)
    status = app.status_var.get()
    check("click on the open file reports it", "already open" in status, status)
    check("click on the open file switches to its tab, no dialog",
          state(port) == ["2", "a.sch", "0"], state(port))
    app.open(a)
    check("a repeated click changes nothing", state(port) == ["2", "a.sch", "0"], state(port))
    check("puts intact", query(port, "info commands puts") == "puts")
    errors = bglog.read_text(encoding="utf-8") if bglog.exists() else ""
    check("no background errors", not errors, errors.strip().replace("\n", " | "))
except OSError as exc:
    check("xschem answers", False, str(exc))
finally:
    for entry in app.xschem_groups.values():
        entry["proc"].kill()

sys.exit(1 if failed else 0)
EOF

kill "$XVFB_PID" 2> /dev/null

if [ $ERROR -eq 1 ] || [ "$DEBUG" = 1 ]; then
    cat "$WORKDIR/check.log"
fi
if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-open xschem tab switching> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-open xschem tab switching> passed."
    exit 0
fi
