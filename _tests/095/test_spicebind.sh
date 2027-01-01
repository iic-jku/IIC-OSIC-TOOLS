#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test spicebind: Icarus Verilog drives an RC low-pass simulated by ngspice, and
# its output switches the digital block back.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/095
DEBUG=${DEBUG:-0}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# tau is 1 us. spicebind reads a logic 1 above 0.7 * VCC (1.26 V), which vout reaches 1.204 us after the rising edge of d.
cat > rc.cir << 'EOF'
* RC low-pass, the output is read as a voltage (vout) and as a logic level (high)
Vd d 0 0 external
R1 d vout 1k
C1 vout 0 1n
Rhigh vout high 1
.tran 1n 10u
.end
EOF
cat > tb.sv << 'EOF'
`timescale 1ns/1ps
// Implemented in rc.cir
module rc_lowpass(input logic d, output real vout, output logic high);
endmodule

module tb;
  logic clk = 0, d = 0, high, fell = 0;
  logic [3:0] count = 0;
  real vout, t_rise, t_fall;

  always #50 clk = ~clk;
  rc_lowpass rc(.d(d), .vout(vout), .high(high));

  // Charge after eight clock cycles, discharge when the analog output is high
  always @(posedge clk) begin
    if (count < 8) count <= count + 1;
    if (count == 7) d <= 1;
    else if (high === 1'b1) d <= 0;
  end

  initial begin
    #700 if (rc.vout > 0.001 || rc.vout < -0.001) $display("FAIL: vout is %f V before the step", rc.vout);
    @(posedge d) t_rise = $realtime;
    #1000 $display("vout one time constant after the step: %f V", rc.vout);
    // 1.8 V * (1 - exp(-1)) = 1.1378 V
    if (rc.vout < 1.12 || rc.vout > 1.155) $display("FAIL: vout is not 1.138 V");
    fork
      begin @(negedge d) fell = 1; end
      #1000;
    join_any
    t_fall = $realtime;
    $display("d fell %0.0f ns after it rose", t_fall - t_rise);
    // The next clock edge after 1204 ns
    if (!fell || t_fall - t_rise < 1200 || t_fall - t_rise > 1400) $display("FAIL: the analog output did not switch the digital block at 1.3 us");
    $display("DONE");
    $finish;
  end
endmodule
EOF

export SPICE_NETLIST=rc.cir HDL_INSTANCE=tb.rc VCC=1.8
if iverilog -g2012 -o tb.vvp tb.sv > sim.log 2>&1 \
    && timeout 300 vvp -M "$TOOLS/spicebind" -m spicebind_vpi tb.vvp >> sim.log 2>&1 < /dev/null \
    && grep -q "^DONE" sim.log && ! grep -q "^FAIL" sim.log; then
    [ "$DEBUG" = 1 ] && cat sim.log
    echo "[INFO] Test <spicebind> passed."
    exit 0
else
    tail -n 40 sim.log
    echo "[ERROR] Test <spicebind> FAILED."
    exit 1
fi
