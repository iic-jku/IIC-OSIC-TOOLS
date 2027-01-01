#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that every bit of a d_cosim block built with Verilator (vlnggen) gets through ngspice.
#
# A one walks over two input vectors, up in one and down in the other, and the block registers both to outputs.
# Every bit has its first transition in a step of its own. Guards two patches in _build/images/ngspice/patches:
# - verilator-shim-64bit.patch: bits 31 and up of a port wider than 32 bits
#   (https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/550)
# - cm-event-alloc-zero.patch: the first transition of an output bit, lost when uninitialised memory holds a one
#   (https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/549)

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/084

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# Whether the lost transition shows depends on the heap contents. This realloc() fills the bytes it adds with
# Digital_t {ONE, STRONG}, the value that hides a first rise.
cat > fill.c << 'EOF'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <malloc.h>
#include <stddef.h>
void *realloc(void *ptr, size_t size)
{
    static void *(*next)(void *, size_t);
    size_t i, old = ptr ? malloc_usable_size(ptr) : 0;
    if (!next)
        next = (void *(*)(void *, size_t))dlsym(RTLD_NEXT, "realloc");
    int *p = next(ptr, size);
    if (p)
        for (i = old / sizeof *p; i < size / sizeof *p; i++)
            p[i] = !(i & 1);
    return p;
}
EOF
if ! gcc -shared -fPIC -o fill.so fill.c -ldl > gcc.log 2>&1; then
    echo "[ERROR] cannot build the realloc() wrapper:"
    head -4 gcc.log
    ERROR=1
fi

cat > bench.py << 'EOF'
"""Write the files of a walking-one bench of the given width (write), or check its waveforms (check)."""
import sys

STEP = 20   # ns per step
mode, w = sys.argv[1], int(sys.argv[2])
top = f"walk{w}"


def bits(port):
    return [f"{port}{i}" for i in range(w - 1, -1, -1)]


def value(port, step):
    """Vector in a step: the one walks up in d and down in b, after a step of zeros."""
    if not 1 <= step <= w:
        return 0
    return 1 << (step - 1 if port == "d" else w - step)


if mode == "write":
    with open(f"{top}.v", "w", encoding="utf-8") as f:
        f.write(f"module {top}(input clk, input [{w-1}:0] d, input [{w-1}:0] b,\n"
                f"  output reg [{w-1}:0] q, output reg [{w-1}:0] r);\n"
                "  always @(posedge clk) begin q <= d; r <= b; end\nendmodule\n")
    with open(f"{top}.stim", "w", encoding="utf-8") as f:
        for step in range(w + 2):
            vec = "".join(f"{value(p, step):0{w}b}" for p in "db")
            for t, clk in ((0, "0"), (10, "1")):
                f.write(f"{step * STEP + t}n " + " ".join(f"{c}s" for c in clk + vec) + "\n")
    d, b, q, r = (" ".join(bits(p)) for p in "dbqr")
    with open(f"{top}.cir", "w", encoding="utf-8") as f:
        f.write(f"""* walking one, {w} bits
V1 n 0 1
R1 n 0 1k
asrc [clk {d} {b}] src
.model src d_source(input_file="{top}.stim")
adut [clk {d} {b}] [{q} {r}] null dut
.model dut d_cosim simulation="./{top}.so"
.control
tran 1n {(w + 2) * STEP}n
eprvcd {q} > {top}_q.vcd
eprvcd {r} > {top}_r.vcd
quit
.endc
.end
""")
    sys.exit(0)


def read_vcd(path):
    """Return [(time in ns, {node: value})] of a file that eprvcd wrote."""
    names, now, t, tick, wave = {}, {}, 0, None, []
    for line in open(path, encoding="utf-8"):
        tok = line.split()
        if line.startswith("$var"):
            names[tok[3]] = tok[4]
        elif line.startswith("$timescale"):
            # ngspice picks the unit from the time step
            tick = int(tok[1]) * {"fs": 1e-6, "ps": 1e-3, "ns": 1, "us": 1e3}[tok[2]]
        elif line.startswith("#"):
            wave.append((t, dict(now)))
            t = int(line[1:]) * tick
        elif tok and line[0] in "01xz":
            now[names[line[1:].strip()]] = line[0]
    return wave + [(t, now)]


bad = {}
for out, src in (("q", "d"), ("r", "b")):
    wave = read_vcd(f"{top}_{out}.vcd")     # one file per port, eprvcd takes 93 nodes at most
    for step in range(w + 2):
        at = step * STEP + 18
        seen = [v for start, v in wave if start <= at][-1]
        for i in range(w):
            got, want = seen.get(f"{out}{i}"), str(value(src, step) >> i & 1)
            if got != want:
                bad.setdefault(f"{out}{i}", f"{out}{i} is {got} at {at} ns")
if bad:
    print(f"{len(bad)} of {2 * w} bits wrong: " + ", ".join(list(bad.values())[:4]))
sys.exit(bool(bad))
EOF

# $1: width, $2: library to preload, $3: what a failure means
check_bits() {
    rm -f "walk$1"_?.vcd
    LD_PRELOAD=$2 ngspice -b "walk$1.cir" > "walk$1.log" 2>&1
    if ! python3 bench.py check "$1" > check.log 2>&1; then
        echo "[ERROR] $3 ($1 bit ports): $(tail -1 check.log)"
        ERROR=1
    elif [ "$DEBUG" = "1" ]; then
        echo "[INFO] $1 bit ports${2:+ with $2}: all bits correct."
    fi
}

for w in 32 33 64; do
    python3 bench.py write $w
    if ! ngspice vlnggen walk$w.v > vlnggen$w.log 2>&1 || [ ! -f walk$w.so ]; then
        echo "[ERROR] vlnggen cannot build walk$w.so:"
        tail -4 vlnggen$w.log
        ERROR=1
    fi &
done
wait
for w in 32 33 64; do
    [ -f walk$w.so ] || ERROR=1
done

if [ $ERROR -eq 0 ]; then
    for w in 32 33 64; do
        check_bits $w "" "d_cosim with a Verilator block passes wrong bits"
    done
    check_bits 32 ./fill.so "d_cosim loses a first transition with used heap memory"
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <ngspice co-simulation, all bits of wide ports> FAILED."
    exit 1
else
    echo "[INFO] Test <ngspice co-simulation, all bits of wide ports> passed."
    exit 0
fi
