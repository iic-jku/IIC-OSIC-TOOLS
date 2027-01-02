#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that a command started without a login shell (docker exec, a CI step,
# another entrypoint) finds the tools, that the environment preset in the image
# agrees with the profile script, and that the presets do not outlive another PDK.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/098
IMAGE_ENV=${RUNS_DIR}/${RAND}/image.env
DEBUG=${DEBUG:-0}
ERROR=0

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# The runner writes the environment of the image. Without the runner, take it
# from the first process, unless that one started below the entrypoint.
if [ -s "$IMAGE_ENV" ]; then
    mapfile -t PRESET < <(grep "=" "$IMAGE_ENV")
elif ! grep -qz "^FOSS_INIT_DONE=" /proc/1/environ; then
    mapfile -d '' -t PRESET < /proc/1/environ
else
    echo "[ERROR] The environment of the image is unknown, start the test with run_integration_tests.sh."
    echo "[ERROR] Test <environment without a login shell> FAILED."
    exit 1
fi
PLAIN=(env -i "${PRESET[@]}" IIC_OSIC_TOOLS_QUIET=1)

# The image has an account for its default UID 1000, whose name Python programs look up (issue #614). An image without
# it can still show one for the UID of the container, which Podman adds itself, so ask for the name.
[ "$("${PLAIN[@]}" getent passwd designer | cut -d: -f3,4)" = "1000:1000" ] || fail "The image has no account for UID 1000."
if [ "$(id -u)" = 1000 ]; then
    "${PLAIN[@]}" python3 -c 'import getpass; getpass.getuser(); import gdsfactory' > user.log 2>&1 || fail "Python does not find the user name without a login shell: $(tail -n 1 user.log)"
fi

# Tools and Python modules without a login shell
for TOOL in ngspice yosys openroad klayout magic xschem librelane sak-drc.sh; do
    "${PLAIN[@]}" bash -c "command -v $TOOL" > /dev/null || fail "$TOOL is not found without a login shell."
done
# shellcheck disable=SC2016
echo 'module t; initial $display("vvp runs"); endmodule' > t.v
"${PLAIN[@]}" bash -c 'iverilog -o t.vvp t.v && vvp t.vvp' > vvp.log 2>&1
grep -q "vvp runs" vvp.log || fail "Icarus Verilog does not run without a login shell: $(tail -n 1 vvp.log)"
IMPORT='import importlib; [print(m, importlib.import_module(m).__file__) for m in ("klayout.db", "openEMS", "ngspyce", "rawfile", "sak_common")]'
"${PLAIN[@]}" python3 -c "$IMPORT" > modules_plain.log 2> import.log || fail "Python modules are missing without a login shell: $(tail -n 1 import.log)"
"${PLAIN[@]}" bash -lc "python3 -c '$IMPORT'" > modules_login.log 2> /dev/null
diff modules_plain.log modules_login.log || fail "Python finds other modules without a login shell."

# The presets against the login shell, once started from the image environment
# and once without the presets, which has to give the same result
VARS=(PATH LD_LIBRARY_PATH PYTHONPATH SAK UVM_HOME _LLN_OVERRIDE_OPENROAD
    PDK PDKPATH STD_CELL_LIBRARY SPICE_USERINIT_DIR KLAYOUT_PATH)
UNSET=()
for VAR in "${VARS[@]}"; do
    [ "$VAR" = PATH ] || UNSET+=(-u "$VAR")
done
"${PLAIN[@]}" env -0 > plain.env
"${PLAIN[@]}" bash -lc 'env -0' > login.env
"${PLAIN[@]}" env "${UNSET[@]}" PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin bash -lc 'env -0' > login_clean.env
python3 - "${VARS[@]}" << 'EOF' || ERROR=1
import sys


def read(name):
    with open(name) as f:
        return dict(e.split("=", 1) for e in f.read().split("\0") if e)


plain, login, clean = read("plain.env"), read("login.env"), read("login_clean.env")
ok = True


def fail(text):
    global ok
    ok = False
    print("[ERROR]", text)


for var in sys.argv[1:]:
    p, l, c = (e.get(var) for e in (plain, login, clean))
    if p is None:
        fail(f"{var} is not preset in the image.")
        continue
    if l != c:
        fail(f"The presets change {var} of a login shell:\n  with    {l}\n  without {c}")
    if var in ("PATH", "PYTHONPATH", "LD_LIBRARY_PATH"):
        # The presets leave out the directories of the user and the architecture.
        c = ":".join(d for d in c.split(":") if "/.local/" not in d and "/gtkwave/" not in d)
    if p != c:
        fail(f"{var} differs from a login shell:\n  preset {p}\n  login  {c}")
sys.exit(not ok)
EOF

# Another PDK given at the container start, without its other variables
# shellcheck disable=SC2016
SHOW='echo "$PDKPATH $STD_CELL_LIBRARY $SPICE_USERINIT_DIR $KLAYOUT_PATH"'
OTHER=$("${PLAIN[@]}" PDK=sky130A bash -lc "$SHOW")
P=/foss/pdks/sky130A
[ "$OTHER" = "$P sky130_fd_sc_hd $P/libs.tech/ngspice /headless/.klayout:$P/libs.tech/klayout:$P/libs.tech/klayout/tech" ] \
    || fail "A login shell with PDK=sky130A keeps settings of the default PDK: $OTHER"

# Compare the login defaults with the quota and the CPU affinity of the test.
QUOTA=$("${PLAIN[@]}" python3 - <<'PY'
import os
from pathlib import Path

root = Path("/sys/fs/cgroup")
try:
    if (root / "cpu.max").is_file():
        q, period = map(int, (root / "cpu.max").read_text().split())
    else:
        cpu = next(root / d for d in ("cpu", "cpu,cpuacct", "cpuacct,cpu")
                   if (root / d / "cpu.cfs_quota_us").is_file() and (root / d / "cpu.cfs_period_us").is_file())
        q = int((cpu / "cpu.cfs_quota_us").read_text())
        period = int((cpu / "cpu.cfs_period_us").read_text())
    if q > 0 and period > 0 and (count := -(-q // period)) < len(os.sched_getaffinity(0)):
        print(count)
except (OSError, StopIteration, ValueError):
    pass
PY
) || fail "Could not determine the CPU quota."
# shellcheck disable=SC2016
SHOW='echo "<${OMP_NUM_THREADS-unset},${OPENBLAS_NUM_THREADS-unset}>"'
THREADS=$("${PLAIN[@]}" bash -lc "$SHOW")
[ "$THREADS" = "<${QUOTA:-unset},${QUOTA:-unset}>" ] || fail "With quota <$QUOTA> the login shell gave $THREADS."
THREADS=$("${PLAIN[@]}" OMP_NUM_THREADS=3 OPENBLAS_NUM_THREADS=5 bash -lc "$SHOW")
[ "$THREADS" = "<3,5>" ] || fail "The login shell changed the requested thread counts to $THREADS."

# Distrobox puts the PATH of the host in front of the one of the image
WRAPPER=$("${PLAIN[@]}" bash -c 'PATH=/usr/local/bin:/usr/bin:/bin:$PATH exec bash -lc "command -v librelane"')
[ "$WRAPPER" = /foss/tools/bin/librelane ] || fail "With other directories first in PATH, a login shell finds $WRAPPER instead of the librelane wrapper."

# Python reads the bytecode installed with the image: no cache prefix by default,
# and one given by the caller stays
if "${PLAIN[@]}" printenv PYTHONPYCACHEPREFIX > /dev/null; then
    fail "The image sets PYTHONPYCACHEPREFIX by default."
fi
# shellcheck disable=SC2016
PREFIX=$("${PLAIN[@]}" bash -lc 'echo "<${PYTHONPYCACHEPREFIX+set}>"')
[ "$PREFIX" = "<>" ] || fail "A login shell sets PYTHONPYCACHEPREFIX by default."
# shellcheck disable=SC2016
PREFIX=$("${PLAIN[@]}" PYTHONPYCACHEPREFIX=/tmp/mine bash -lc 'echo "<$PYTHONPYCACHEPREFIX>"')
[ "$PREFIX" = "</tmp/mine>" ] || fail "A login shell replaces the PYTHONPYCACHEPREFIX of the caller with $PREFIX."

# The Python files of the PDKs and the SAK have bytecode that fits the source
# (its header holds the time and size of the source), unless they do not compile
python3 -W ignore - "${PDK_ROOT:-/foss/pdks}" "${TOOLS:-/foss/tools}/sak" > bytecode.log << 'EOF'
import os
import struct
import sys
from importlib.util import cache_from_source

sys.pycache_prefix = None
for root in sys.argv[1:]:
    for path, _, files in os.walk(root):
        for name in (os.path.join(path, f) for f in files if f.endswith(".py")):
            if not os.path.isfile(name):
                continue
            stat = os.stat(name)
            fits = struct.pack("<III", 0, int(stat.st_mtime) & 0xFFFFFFFF, stat.st_size & 0xFFFFFFFF)
            try:
                with open(cache_from_source(name), "rb") as f:
                    if f.read(16)[4:] == fits:
                        continue
            except OSError:
                pass
            try:
                with open(name, "rb") as f:
                    compile(f.read(), name, "exec")
            except (SyntaxError, ValueError):
                continue
            print(name)
EOF
[ -s bytecode.log ] && fail "$(wc -l < bytecode.log) Python files of the PDKs or the SAK have no matching bytecode, e.g. $(head -n 1 bytecode.log)."

if [ "$DEBUG" = 1 ]; then
    tr '\0' '\n' < plain.env
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <environment without a login shell> FAILED."
    exit 1
else
    echo "[INFO] Test <environment without a login shell> passed."
    exit 0
fi
