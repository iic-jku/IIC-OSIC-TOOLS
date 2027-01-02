#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that a click in sak-open.py on a schematic already open in its shared
# xschem switches to that tab without a dialog, also through a symlink, that the
# instance keeps answering, and that a click while xschem still starts starts no
# second instance. load_new_window showed an "already open" warning there, and a
# remote command waiting in a dialog leaves xschem without `puts`.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
WORKDIR=${RUNS_DIR}/${RAND}/069
SAK_OPEN=${SAK_OPEN:-/foss/tools/sak/sak-open.py}

mkdir -p "$WORKDIR/design/slow"
for cell in a b slow/c; do
    printf 'v {xschem version=3.4.5 file_version=1.2}\nG {}\nK {}\nV {}\nS {}\nE {}\n' > "$WORKDIR/design/$cell.sch"
done
ln -sf a.sch "$WORKDIR/design/link.sch"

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
import importlib.util, os, shlex, shutil, socket, sys, time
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

def xschems_in(directory):
    """PIDs of the processes named xschem whose working directory is `directory`."""
    found = []
    for entry in Path("/proc").iterdir():
        try:
            if (entry / "comm").read_text(encoding="utf-8").strip() == "xschem" \
                    and Path(os.readlink(entry / "cwd")) == directory:
                found.append(int(entry.name))
        except (OSError, ValueError):
            pass
    return found

tcl_word = getattr(mod, "tcl_word", None)
odd = "".join(chr(i) for i in range(1, 256)) + "€"
check("tcl_word quotes every character",
      tcl_word is not None and app.win.tk.eval("set ::x " + tcl_word(odd)) == odd)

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
    app.open(b)
    app.open(root / "link.sch")
    status = app.status_var.get()
    check("click on a symlink to the open file switches to its tab",
          "already open" in status and state(port) == ["2", "a.sch", "0"],
          f"{status}, {state(port)}")
    check("puts intact", query(port, "info commands puts") == "puts")
    errors = bglog.read_text(encoding="utf-8") if bglog.exists() else ""
    check("no background errors", not errors, errors.strip().replace("\n", " | "))

    # An xschem that needs longer to listen than the click waits for.
    slowbin = workdir / "slowbin"
    slowbin.mkdir(exist_ok=True)
    (slowbin / "xschem").write_text(
        f'#!/bin/sh\nsleep 6\nexec {shutil.which("xschem")} "$@"\n', encoding="utf-8")
    (slowbin / "xschem").chmod(0o755)
    path_before = os.environ["PATH"]
    os.environ["PATH"] = f"{slowbin}:{path_before}"
    slow = (root / "slow").resolve()
    app.open(slow / "c.sch")
    time.sleep(0.3)
    app.open(slow / "c.sch")
    os.environ["PATH"] = path_before
    status = app.status_var.get()
    check("click while xschem starts starts no second instance",
          len(xschems_in(slow)) == 1 and "still starting" in status,
          f"{len(xschems_in(slow))} instances, {status}")
except OSError as exc:
    check("xschem answers", False, str(exc))
finally:
    for entry in app.xschem_groups.values():
        entry["proc"].kill()
    for pid in xschems_in((root / "slow").resolve()):
        os.kill(pid, 9)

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
