#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that xezim simulates SystemVerilog in the ways the image supports
# (see https://github.com/iic-jku/IIC-OSIC-TOOLS/issues/489):
# a clocked counter with an FST dump, a DPI-C import compiled from a C source
# in the file list (the image has no clang, so xezim falls back to cc), a UVM
# test against the library in $UVM_HOME (package without and with DPI), and a
# cocotb test through the runner backend xezim_runner.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/068

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1:"
    tail -4 "$2"
    ERROR=1
}

pass() {
    [ "$DEBUG" = "1" ] && echo "[INFO] $1 passed."
    return 0
}

# --- Counter with FST dump -----------------------------------------------------
cat > counter.sv << 'EOF'
module counter_tb;
  logic clk = 0, rst = 1;
  logic [3:0] count;
  always #5 clk = ~clk;
  always_ff @(posedge clk) count <= rst ? '0 : count + 1;
  initial begin
    #12 rst = 0;
    repeat (3) @(posedge clk) $display("t=%0t count=%0d", $time, count);
    $finish;
  end
endmodule
EOF

if xezim --fst counter.fst counter.sv > counter.log 2>&1 && grep -q "t=35 count=2" counter.log; then
    # the dump must decode and hold the counter signal
    if fst2vcd counter.fst 2> /dev/null | grep -q " count "; then
        pass "Counter simulation with FST dump"
    else
        fail "xezim wrote no readable FST dump" counter.log
    fi
else
    fail "xezim cannot simulate the counter" counter.log
fi

# --- DPI-C import, C source in the file list -----------------------------------
cat > dpi_tb.sv << 'EOF'
module dpi_tb;
  import "DPI-C" function int add3(input int a);
  initial begin
    $display("dpi=%0d", add3(39));
    $finish;
  end
endmodule
EOF
cat > add3.c << 'EOF'
#include "svdpi.h"
int add3(int a) { return a + 3; }
EOF

if xezim dpi_tb.sv add3.c > dpi.log 2>&1 && grep -q "dpi=42" dpi.log; then
    pass "DPI-C import"
else
    fail "xezim cannot compile or call the DPI-C function" dpi.log
fi

# --- UVM against $UVM_HOME -----------------------------------------------------
cat > uvm_tb.sv << 'EOF'
module tb;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  class hello_test extends uvm_test;
    `uvm_component_utils(hello_test)
    function new(string name, uvm_component parent = null);
      super.new(name, parent);
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      `uvm_info("HELLO", "UVM is alive", UVM_LOW)
      phase.drop_objection(this);
    endtask
    function void report_phase(uvm_phase phase);
      $display("** UVM TEST PASSED **");
    endfunction
  endclass
  initial run_test("hello_test");
endmodule
EOF

run_uvm() {
    local variant=$1
    if xezim -s tb -I "${UVM_HOME}" "${UVM_HOME}/uvm_pkg_$variant.svh" uvm_tb.sv +UVM_NO_RELNOTES > "uvm_$variant.log" 2>&1 \
        && grep -q "UVM is alive" "uvm_$variant.log" && grep -q "UVM TEST PASSED" "uvm_$variant.log"; then
        pass "UVM test ($variant)"
    else
        fail "UVM test ($variant) did not run to the report phase" "uvm_$variant.log"
    fi
}

if [ -z "${UVM_HOME}" ] || [ ! -f "${UVM_HOME}/uvm_pkg_nodpi.svh" ]; then
    echo "[ERROR] UVM_HOME is unset or holds no UVM package (UVM_HOME=${UVM_HOME})."
    ERROR=1
else
    run_uvm nodpi
    run_uvm dpi
fi

# --- cocotb through xezim_runner -----------------------------------------------
cat > dut.sv << 'EOF'
module dut(input logic clk, input logic [7:0] a, output logic [7:0] q);
  always_ff @(posedge clk) q <= a + 8'd1;
endmodule
EOF
cat > test_dut.py << 'EOF'
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge


@cocotb.test()
async def inc(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.a.value = 41
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    assert dut.q.value == 42
EOF
cat > run_test.py << 'EOF'
import xezim_runner  # noqa: F401, registers the xezim backend
from cocotb_tools.runner import get_runner

runner = get_runner("xezim")
runner.build(sources=["dut.sv"], hdl_toplevel="dut", build_dir="sim_build")
runner.test(hdl_toplevel="dut", test_module="test_dut")
EOF

if python3 run_test.py > cocotb.log 2>&1 && grep -q "TESTS=1 PASS=1 FAIL=0" cocotb.log; then
    pass "cocotb test"
else
    fail "cocotb test with the xezim runner failed" cocotb.log
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <xezim simulation> FAILED."
    exit 1
else
    echo "[INFO] Test <xezim simulation> passed."
    exit 0
fi
