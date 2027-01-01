#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sby proves a correct property and finds the counterexample of a wrong
# one, with a VCD trace, with each solver of the image: yices, bitwuzla and z3
# (engine smtbmc) and rIC3 (engines aiger and btor, the latter also needs btorsim).

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/089
DEBUG=${DEBUG:-0}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

cat > counter.sv << 'EOF'
module counter(input logic clk, input logic rst, input logic en);
  logic [3:0] cnt = 0;
  always_ff @(posedge clk)
    if (rst || cnt == 9) cnt <= 0;
    else if (en) cnt <= cnt + 1;
  always_comb assert (cnt < `LIMIT);
endmodule
EOF

# check <name> <mode> <limit> <expected status> <engine>
check() {
    local name=$1 mode=$2 limit=$3 expected=$4 engine=$5
    cat > "$name.sby" << EOF
[options]
mode $mode
depth 15
expect $expected

[engines]
$engine

[script]
read -formal -DLIMIT=$limit counter.sv
prep -top counter

[files]
counter.sv
EOF
    if ! timeout 300 sby -f "$name.sby" > "$name.log" 2>&1; then
        echo "[ERROR] sby with engine <$engine>, mode $mode: expected $expected."
        tail -n 20 "$name.log"
        ERROR=1
    elif [ "$expected" = fail ] && [ ! -s "$name/engine_0/trace.vcd" ]; then
        echo "[ERROR] sby with engine <$engine>, mode $mode: no VCD trace of the counterexample."
        ERROR=1
    elif [ "$DEBUG" = 1 ]; then
        echo "[INFO] sby with engine <$engine>, mode $mode: $expected."
    fi
}

# The counter runs from 0 to 9, so the limit 10 holds and the limit 7 does not.
for solver in yices bitwuzla z3; do
    check "${solver}_pass" prove 10 pass "smtbmc $solver"
    check "${solver}_fail" bmc 7 fail "smtbmc $solver"
done
for engine in aiger btor; do
    check "${engine}_ric3_pass" prove 10 pass "$engine rIC3"
    check "${engine}_ric3_bmc" bmc 10 pass "$engine rIC3"
    check "${engine}_ric3_fail" bmc 7 fail "$engine rIC3"
done

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sby solvers> FAILED."
    exit 1
else
    echo "[INFO] Test <sby solvers> passed."
    exit 0
fi
