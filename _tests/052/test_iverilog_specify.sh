#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that Icarus Verilog elaborates and simulates a flip-flop of the IHP and
# the sky130 HD standard cells with specify blocks enabled (-gspecify), as an
# SDF gate-level simulation does.
#
# The cells declare $setuphold and $recrem with delayed reference and data
# signals. steveicarus/iverilog PR 1743 ($recrem) and PR 1745 ($setuphold)
# rejected them under -gspecify until PR 1875 (steveicarus/iverilog#1871).
# The sky130 cell adds timestamp/timecheck conditions, which were rejected until
# PR 1883. Since then they are a warning.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/052

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

cat > tb.v << 'EOF'
module tb;
  reg clk = 0, d = 0, rst = 0;
  wire q, qn;
  `CELL u (.Q(q), .Q_N(qn), .D(d), .RESET_B(rst), .CLK(clk));
  always #5 clk = ~clk;
  initial begin #12 rst = 1; d = 1; #20 $display("Q=%b", q); $finish; end
endmodule
EOF

for pdk in sg13g2 sg13cmos5l; do
    lib="$PDK_ROOT/ihp-$pdk/libs.ref/${pdk}_stdcell/verilog"
    srcs=("$lib/${pdk}_stdcell.v")
    [ -f "$lib/${pdk}_udp.v" ] && srcs+=("$lib/${pdk}_udp.v")
    if ! iverilog -gspecify -DCELL="${pdk}_dfrbp_1" -o "$pdk.vvp" tb.v "${srcs[@]}" > "$pdk.log" 2>&1; then
        echo "[ERROR] iverilog -gspecify cannot elaborate ${pdk}_dfrbp_1, see <$WORKDIR/$pdk.log>."
        ERROR=1
    elif ! vvp -n "$pdk.vvp" 2>&1 | tee -a "$pdk.log" | grep -q "^Q=1$"; then
        echo "[ERROR] ${pdk}_dfrbp_1 does not capture D=1 in the simulation, see <$WORKDIR/$pdk.log>."
        ERROR=1
    elif [ "$DEBUG" = 1 ]; then
        echo "[INFO] ${pdk}_dfrbp_1 elaborates and simulates with -gspecify."
    fi
done

cat > tb_sky130.v << 'EOF'
`timescale 1ns/1ps
module tb;
  reg clk = 0, d = 0, rst = 0;
  wire q;
  sky130_fd_sc_hd__dfrtp_1 u (.Q(q), .D(d), .RESET_B(rst), .CLK(clk),
                              .VPWR(1'b1), .VGND(1'b0), .VPB(1'b1), .VNB(1'b0));
  always #5 clk = ~clk;
  initial begin #12 rst = 1; d = 1; #20 $display("Q=%b", q); $finish; end
endmodule
EOF

lib="$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/verilog"
if ! iverilog -gspecify -DUSE_POWER_PINS -o sky130.vvp tb_sky130.v "$lib/primitives.v" "$lib/sky130_fd_sc_hd.v" > sky130.log 2>&1; then
    echo "[ERROR] iverilog -gspecify cannot elaborate sky130_fd_sc_hd__dfrtp_1, see <$WORKDIR/sky130.log>."
    ERROR=1
elif ! vvp -n sky130.vvp 2>&1 | tee -a sky130.log | grep -q "^Q=1$"; then
    echo "[ERROR] sky130_fd_sc_hd__dfrtp_1 does not capture D=1 in the simulation, see <$WORKDIR/sky130.log>."
    ERROR=1
elif [ "$DEBUG" = 1 ]; then
    echo "[INFO] sky130_fd_sc_hd__dfrtp_1 elaborates and simulates with -gspecify."
fi

# the digital example of the image, without specify blocks
if ! cp /foss/examples/demo_sky130A/dig/counter{,_tb}.v . || ! iverilog -o counter_tb.vvp counter_tb.v > counter.log 2>&1 || ! vvp -n counter_tb.vvp >> counter.log 2>&1; then
    echo "[ERROR] The example demo_sky130A/dig does not simulate, see <$WORKDIR/counter.log>."
    ERROR=1
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <iverilog -gspecify with the IHP and sky130 standard cells> FAILED."
    exit 1
else
    echo "[INFO] Test <iverilog -gspecify with the IHP and sky130 standard cells> passed."
    exit 0
fi
