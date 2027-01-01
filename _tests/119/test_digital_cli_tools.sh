#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Run digital command line tools that no other test runs directly: sv2v, slang, svck, nvc, covered, kepler-formal and mcy.
# Each one gets a small input with a known result and, where it gives a verdict, a second input it has to reject.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
TEST_NAME="digital command line tools"
WORKDIR=${RUNS_DIR}/${RAND}/119
mkdir -p "$WORKDIR" && cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1, see <$WORKDIR>."
    ERROR=1
}

ok() {
    [ "$DEBUG" = 1 ] && echo "[INFO] $1"
    return 0
}

# sv2v: the converted module has to simulate in plain Verilog mode, a syntax error fails
cat > xor.sv << 'EOF'
module xor4 (input logic [3:0] a, b, output logic [3:0] y);
  typedef enum logic {A, B} sel_t;
  always_comb y = a ^ b;
endmodule
EOF
sed 's/a ^ b;/a ^ b/' xor.sv > xor_bad.sv
cat > xor_tb.v << 'EOF'
module tb;
  wire [3:0] y;
  xor4 dut (.a(4'd12), .b(4'd10), .y(y));
  initial begin #1 $display("y=%0d", y); $finish; end
endmodule
EOF
if sv2v xor.sv > xor.v 2> sv2v.log && iverilog -g2001 -o xor.vvp xor_tb.v xor.v 2>> sv2v.log && vvp -n xor.vvp | grep -q '^y=6$' && ! sv2v xor_bad.sv > /dev/null 2>> sv2v.log; then
    ok "sv2v"
else
    fail "sv2v does not convert a module that simulates, or accepts a syntax error"
fi

if slang xor.sv > slang.log 2>&1 && grep -q 'Build succeeded: 0 errors' slang.log && ! slang xor_bad.sv >> slang.log 2>&1; then
    ok "slang"
else
    fail "slang does not accept a module, or accepts a syntax error"
fi

# svck exits with 0 in any case, so look at the rules it reports
echo 'class pkt; rand int len; endclass' > cls.sv
svck -t cls.sv > svck_cls.log 2>&1
svck -t xor.sv > svck_xor.log 2>&1
if grep -q 'Violation: \[R115\]' svck_cls.log && grep -q 'Summary:' svck_xor.log && ! grep -q 'Violation: \[R115\]' svck_xor.log; then
    ok "svck"
else
    fail "svck does not report a class outside of a package, or reports one in a module"
fi

vhdl() {
    cat << EOF
entity t is end entity;
architecture a of t is
begin
  process begin
    assert 2 + 2 = $1 report "sum is wrong" severity failure;
    report "nvc done";
    wait;
  end process;
end architecture;
EOF
}
vhdl 4 > good.vhd
vhdl 5 > bad.vhd
if nvc --work=good -a good.vhd -e t -r t > nvc.log 2>&1 && grep -q 'nvc done' nvc.log && ! nvc --work=bad -a bad.vhd -e t -r t >> nvc.log 2>&1; then
    ok "nvc"
else
    fail "nvc does not simulate an entity, or passes a failing assertion"
fi

cat > cnt.v << 'EOF'
module cnt (input clk, input rst, input down, output reg [3:0] q);
  always @(posedge clk or posedge rst)
    if (rst) q <= 4'd0;
    else if (down) q <= q - 4'd1;
    else q <= q + 4'd1;
endmodule
EOF
cat > cnt_tb.v << 'EOF'
module tb;
  reg clk = 0, rst = 1, down = 0;
  wire [3:0] q;
  cnt dut (.clk(clk), .rst(rst), .down(down), .q(q));
  always #5 clk = ~clk;
  initial begin
    $dumpfile("cnt.vcd"); $dumpvars(0, tb);
    #12 rst = 0; #200;
    if ($test$plusargs("down")) begin down = 1; #50; end
    $finish;
  end
endmodule
EOF
# line_coverage <plusarg>: percentage of the lines of cnt that ran
# covered cannot read the "$comment" block that Icarus Verilog writes into the VCD ('Badly placed token "Show"'), so it is removed.
line_coverage() {
    vvp -n cnt.vvp "$1" > /dev/null &&
        sed -i '/^\$comment/,/^\$end/d' cnt.vcd &&
        covered score -t cnt -i tb.dut -v cnt.v -vcd cnt.vcd -o cnt.cdd >> covered.log 2>&1 &&
        covered report -m l cnt.cdd 2>> covered.log | awk '$1 == "cnt" { print $NF; exit }'
}
iverilog -o cnt.vvp cnt_tb.v cnt.v
PART=$(line_coverage +up)
FULL=$(line_coverage +down)
if [ "$FULL" = "100%" ] && [ -n "$PART" ] && [ "$PART" != "100%" ]; then
    ok "covered"
else
    fail "covered reports a line coverage of <$PART> without and <$FULL> with the down count, expected less than 100% and 100%"
fi

# kepler-formal: y = ab + ac equals a(b + c), but not a(b xor c)
gunzip -c "$PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell_typ_1p20V_25C.lib.gz" > cells.lib || fail "no Liberty file of ihp-sg13g2"
cat > ref.v << 'EOF'
module m (a, b, c, y);
  input a, b, c; output y; wire n1, n2;
  sg13g2_and2_1 u1 (.A(a), .B(b), .X(n1));
  sg13g2_and2_1 u2 (.A(a), .B(c), .X(n2));
  sg13g2_or2_1 u3 (.A(n1), .B(n2), .X(y));
endmodule
EOF
for gate in or2_1 xor2_1; do
    cat > "$gate.v" << EOF
module m (a, b, c, y);
  input a, b, c; output y; wire n;
  sg13g2_$gate u1 (.A(b), .B(c), .X(n));
  sg13g2_and2_1 u2 (.A(a), .B(n), .X(y));
endmodule
EOF
    timeout 60 kepler-formal -verilog -v lec ref.v "$gate.v" cells.lib > "kepler_$gate.log" 2>&1
    echo "exit code $?" >> "kepler_$gate.log"
done
if grep -q '^exit code 0$' kepler_or2_1.log && ! grep -q '^exit code 0$' kepler_xor2_1.log && ! grep -qi 'loading failed' kepler_xor2_1.log; then
    ok "kepler-formal"
else
    fail "kepler-formal does not tell equal from different netlists"
fi

# mcy: the testbench checks all inputs, so it finds every mutation except the unchanged design (mutation 1)
# mcy finds its scripts next to the path it is started with, so the link in $TOOLS/bin does not work for a test that needs $SCRIPTS
MCY=$TOOLS/yosys/bin/mcy
mkdir -p mcy && cd mcy || exit 1
echo 'module dut (input [1:0] a, b, output [2:0] y); assign y = a + b; endmodule' > dut.v
cat > tb.v << 'EOF'
module tb;
  reg [1:0] a, b;
  wire [2:0] y;
  integer i;
  dut d (.a(a), .b(b), .y(y));
  initial begin
    for (i = 0; i < 16; i = i + 1) begin
      {a, b} = i; #1;
      if (y !== a + b) begin $display("FAIL"); $finish; end
    end
    $display("PASS");
    $finish;
  end
endmodule
EOF
cat > sim.sh << 'EOF'
set -e
bash "$SCRIPTS/create_mutated.sh" -o mutated.v
iverilog -o sim.vvp "$PRJDIR/tb.v" mutated.v
echo "1 $(vvp -n sim.vvp | grep -m1 -oE 'PASS|FAIL')" > output.txt
EOF
cat > config.mcy << 'EOF'
[options]
size 8
tags COVERED UNCOVERED

[script]
read_verilog dut.v
prep -top dut

[files]
dut.v

[logic]
if result("sim") == "FAIL":
    tag("COVERED")
else:
    tag("UNCOVERED")

[report]
print("covered %d, uncovered %d" % (tags("COVERED"), tags("UNCOVERED")))

[test sim]
expect PASS FAIL
run bash $PRJDIR/sim.sh
EOF
if "$MCY" init > mcy.log 2>&1 && timeout 120 "$MCY" run -j2 >> mcy.log 2>&1 && grep -q 'covered 7, uncovered 1' mcy.log; then
    ok "mcy"
else
    fail "mcy does not find 7 of 8 mutations"
fi
cd ..

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <$TEST_NAME> FAILED."
    exit 1
else
    echo "[INFO] Test <$TEST_NAME> passed."
    exit 0
fi
