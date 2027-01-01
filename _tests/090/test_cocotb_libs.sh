#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the cocotb libraries cocotbext-axi (AXI-Lite master writes to and reads
# from the RAM model) and cocotb-coverage (constrained random data and a cover
# point) with the installed cocotb and Icarus Verilog.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/090
DEBUG=${DEBUG:-0}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# Only the wires of the bus, both ends are cocotb models. They are ports because
# Icarus Verilog removes unused internal signals.
cat > axil_bus.sv << 'EOF'
`timescale 1ns/1ps
module axil_bus(
  input logic clk, rst,
  input logic [15:0] axil_awaddr, axil_araddr,
  input logic [2:0]  axil_awprot, axil_arprot,
  input logic [31:0] axil_wdata, axil_rdata,
  input logic [3:0]  axil_wstrb,
  input logic [1:0]  axil_bresp, axil_rresp,
  input logic axil_awvalid, axil_awready, axil_wvalid, axil_wready, axil_bvalid, axil_bready,
  input logic axil_arvalid, axil_arready, axil_rvalid, axil_rready
);
endmodule
EOF
cat > test_axil.py << 'EOF'
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge
from cocotb_coverage.coverage import CoverPoint, coverage_db
from cocotb_coverage.crv import Randomized
from cocotbext.axi import AxiLiteBus, AxiLiteMaster, AxiLiteRam


class Word(Randomized):
    def __init__(self):
        super().__init__()
        self.addr = 0
        self.data = 0
        self.add_rand("addr", list(range(0, 256, 4)))
        self.add_rand("data", list(range(256)))
        self.add_constraint(lambda addr, data: data > addr)


@CoverPoint("top.half", xf=lambda w: w.addr >= 128, bins=[False, True])
def sample(w):
    pass


@cocotb.test()
async def write_read(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst.value = 1
    bus = AxiLiteBus.from_prefix(dut, "axil")
    master = AxiLiteMaster(bus, dut.clk, dut.rst)
    ram = AxiLiteRam(bus, dut.clk, dut.rst, size=2**16)
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst.value = 0

    half = coverage_db["top.half"]
    for _ in range(200):
        w = Word()
        w.randomize()
        assert w.data > w.addr
        sample(w)
        await master.write_dword(w.addr, w.data)
        assert ram.read_dword(w.addr) == w.data
        assert await master.read_dword(w.addr) == w.data
        if half.coverage == half.size:
            break
    assert half.coverage == half.size == 2
EOF
cat > run_test.py << 'EOF'
from cocotb_tools.runner import get_runner

runner = get_runner("icarus")
runner.build(sources=["axil_bus.sv"], hdl_toplevel="axil_bus", build_dir="sim_build")
runner.test(hdl_toplevel="axil_bus", test_module="test_axil")
EOF

if python3 run_test.py > cocotb.log 2>&1 && grep -q "TESTS=1 PASS=1 FAIL=0" cocotb.log; then
    [ "$DEBUG" = 1 ] && cat cocotb.log
    echo "[INFO] Test <cocotb libraries> passed."
    exit 0
else
    tail -n 40 cocotb.log
    echo "[ERROR] Test <cocotb libraries> FAILED."
    exit 1
fi
