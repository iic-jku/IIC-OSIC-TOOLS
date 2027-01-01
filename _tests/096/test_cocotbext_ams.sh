#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test cocotbext-ams: a cocotb test with Icarus Verilog and ngspice, where a digital
# block drives an RC low-pass and its output switches the digital block back.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/096
DEBUG=${DEBUG:-0}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# tau is 1 us. The threshold of 1.26 V is reached 1.204 us after the rising edge of d.
cat > rc.cir << 'EOF'
.subckt rc_lowpass d vout vdd vss
R1 d vout 1k
C1 vout vss 1n
.ends
EOF
cat > tb.sv << 'EOF'
`timescale 1ns/1ps
// Implemented in rc.cir
module rc_lowpass(input logic d, output logic vout);
endmodule

module tb(input logic clk);
  logic d = 0, vout;
  logic [3:0] count = 0;

  rc_lowpass rc(.d(d), .vout(vout));

  // Charge after eight clock cycles, discharge when the analog output is high
  always @(posedge clk) begin
    if (count < 8) count <= count + 1;
    if (count == 7) d <= 1;
    else if (vout === 1'b1) d <= 0;
  end
endmodule
EOF
cat > test_rc.py << 'EOF'
import math

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer, with_timeout
from cocotb.utils import get_sim_time
from cocotbext.ams import AnalogBlock, DigitalPin, MixedSignalBridge


@cocotb.test()
async def rc_lowpass(dut):
    block = AnalogBlock(
        name="rc",
        spice_file="rc.cir",
        subcircuit="rc_lowpass",
        digital_pins={
            "d": DigitalPin("input", vdd=1.8),
            "vout": DigitalPin("output", vdd=1.8, threshold=1.26),
        },
        vdd=1.8,
        tran_step="1n",
    )
    bridge = MixedSignalBridge(dut, [block], max_sync_interval_ns=5)
    cocotb.start_soon(Clock(dut.clk, 100, unit="ns").start())
    simulation = cocotb.start_soon(bridge.start(duration_ns=3000))

    try:
        await with_timeout(RisingEdge(dut.d), 2, "us")
        rise = get_sim_time("ns")
        assert abs(bridge.get_analog_voltage("rc", "vout")) < 0.001

        await Timer(1, "us")
        vout = bridge.get_analog_voltage("rc", "vout")
        dut._log.info("vout one time constant after the step: %f V", vout)
        assert math.isclose(vout, 1.8 * (1 - math.exp(-1)), rel_tol=0.015)

        await with_timeout(FallingEdge(dut.d), 1, "us")
        delay = get_sim_time("ns") - rise
        dut._log.info("d fell %.0f ns after it rose", delay)
        assert 1200 <= delay <= 1400
    finally:
        # A test that ends while ngspice runs leaves its thread hanging
        await simulation
EOF
cat > run_test.py << 'EOF'
import os

from cocotb_tools.runner import get_runner

runner = get_runner("icarus")
runner.build(sources=["tb.sv"], hdl_toplevel="tb", build_dir="sim_build")
runner.test(hdl_toplevel="tb", test_module="test_rc", test_dir=os.getcwd())
EOF

if timeout 120 python3 run_test.py > cocotb.log 2>&1 < /dev/null && grep -q "TESTS=1 PASS=1 FAIL=0" cocotb.log; then
    [ "$DEBUG" = 1 ] && cat cocotb.log
    echo "[INFO] Test <cocotbext-ams> passed."
    exit 0
else
    tail -n 40 cocotb.log
    echo "[ERROR] Test <cocotbext-ams> FAILED."
    exit 1
fi
