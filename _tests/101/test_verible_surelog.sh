#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that the SystemVerilog parsers verible-verilog-syntax and surelog accept
# a correct module and reject one with a syntax error.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/101
DEBUG=${DEBUG:-0}
ERROR=0

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

echo 'module top(input logic a, output logic y); assign y = ~a; endmodule' > good.sv
echo 'module top(input logic a, output logic y); assign y = ; endmodule' > bad.sv

verible-verilog-syntax good.sv > verible_good.log 2>&1 || fail "verible-verilog-syntax rejects a correct module."
verible-verilog-syntax bad.sv > verible_bad.log 2>&1 && fail "verible-verilog-syntax accepts a syntax error."
grep -q "bad.sv:1:.*syntax error" verible_bad.log || fail "verible-verilog-syntax does not report the syntax error."

surelog -parse -sverilog -o good good.sv > surelog_good.log 2>&1 || fail "surelog rejects a correct module."
surelog -parse -sverilog -o bad bad.sv > surelog_bad.log 2>&1 && fail "surelog accepts a syntax error."
grep -q "bad.sv:1:.*Syntax error" surelog_bad.log || fail "surelog does not report the syntax error."

if [ "$DEBUG" = 1 ]; then
    cat ./*.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <verible and surelog> FAILED."
    exit 1
else
    echo "[INFO] Test <verible and surelog> passed."
    exit 0
fi
