#!/bin/bash
# SPDX-FileCopyrightText: 2026 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-verilog2sym.py writes and checks the Xschem symbols of a digital macro: the gate-level symbol from a
# powered netlist and the RTL symbol (ngspice d_cosim) from the .vvp file of Icarus Verilog. The RTL symbol is
# simulated with Icarus Verilog and Verilator, since a wrong pin order gives no error there.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/80
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
V2S=${SAK_VERILOG2SYM:-sak-verilog2sym.py}

fail() {
    echo "[ERROR] $1"
    [ -n "$DEBUG" ] && cat out.txt
    ERROR=1
}

# check <name> <expected exit> <text the output has to contain> <arguments...>
check() {
    local name=$1 want=$2 text=$3 rc
    shift 3
    "$V2S" "$@" > out.txt 2>&1
    rc=$?
    [ $rc -eq "$want" ] || fail "$name: exit code $rc, expected $want"
    grep -qF -- "$text" out.txt || fail "$name: '$text' is not in the output"
}

# broken <name> <text> <sed expression> <good symbol> <arguments...>: the changed symbol has to fail the check
broken() {
    local name=$1 text=$2 expr=$3 good=$4
    shift 4
    sed "$expr" "$good" > broken.sym
    cmp -s broken.sym "$good" && fail "$name: the sed expression changed nothing"
    check "$name" 1 "$text" "$@" broken.sym --check
}

# xschem_keeps <symbol>: Xschem saves the symbol as it was written, up to the version in the first line.
# The trailing space shows that Xschem wrote the file, since it skips the save of an unmodified one.
xschem_keeps() {
    sed '$s/$/ /' "$1" > saved.sym
    (unset DISPLAY; xschem -r -x -q --command 'xschem set_modify 1; xschem save; exit' saved.sym) > out.txt 2>&1
    cmp -s <(tail -n +2 "$1") <(tail -n +2 saved.sym) || fail "$1: Xschem did not save it or saves it differently"
}

# ---- gate-level symbol ----
cat > mac.pnl.v <<'EOV'
module mac(VDD, VSS, clk_i, d_i, q_o);
  inout VDD;
  wire VDD;
  inout VSS;
  input clk_i;
  input [3:0] d_i;
  output [3:0] q_o;
  wire [3:0] q_o;
  inv_1 u0 (.VDD(VDD), .VSS(VSS), .A(d_i[0]), .Y(q_o[0]));
endmodule
EOV
check "write the gate-level symbol" 0 "5 ports of 'mac' as 5 pins" mac.pnl.v mac.sym
grep -qF '{name=d_i[0..3] dir=in sim_pinname=d_i}' mac.sym || fail "bus pin of the gate-level symbol"
check "check the gate-level symbol" 0 "5 pins match the 5 ports" mac.pnl.v mac.sym --check
check "keep an existing symbol" 2 "already exists" mac.pnl.v mac.sym
check "overwrite with --force" 0 "Wrote mac.sym" mac.pnl.v mac.sym --force
xschem_keeps mac.sym

sed 's/name=clk_i /name=di_clock /' mac.sym > renamed.sym
check "renamed pin" 0 "5 pins match" mac.pnl.v renamed.sym --check
broken "pin without sim_pinname" "has no sim_pinname" 's/ sim_pinname=clk_i//' mac.sym mac.pnl.v
broken "wrong direction" "is an input port" 's/name=clk_i dir=in /name=clk_i dir=out /' mac.sym mac.pnl.v
broken "narrow bus" "has the port 'd_i[3]'" 's/name=d_i\[0\.\.3\]/name=d_i[0..2]/' mac.sym mac.pnl.v
broken "missing pin" "has the port 'clk_i'" '/{name=clk_i /d' mac.sym mac.pnl.v
broken "extra pin" "expects the port 'rst_i'" 's/^B 5 .*{name=clk_i .*/&\n&/; s/name=clk_i dir=in sim_pinname=clk_i/name=rst_i dir=in sim_pinname=rst_i/2' mac.sym mac.pnl.v
broken "two pins on one port" "several pins map" '/{name=clk_i /p' mac.sym mac.pnl.v
sed 's/^\(B 5 .*\){name=d_i\[0\.\.3\] dir=in sim_pinname=d_i}/\1{name=a0 dir=in sim_pinname=d_i[0]}\n\1{name=a1 dir=in sim_pinname=d_i[1]}\n\1{name=a2 dir=in sim_pinname=d_i[2]}\n\1{name=a3 dir=in sim_pinname=d_i[3]}/' mac.sym > bits.sym
check "pins on single bits" 0 "8 pins match the 5 ports" mac.pnl.v bits.sym --check
broken "wrong direction of one bit" "pin 'a2' is dir=out" 's/name=a2 dir=in/name=a2 dir=out/' bits.sym mac.pnl.v
check "symbol type" 0 "Wrote sub.sym" mac.pnl.v sub.sym --type subcircuit
grep -qx 'K {type=subcircuit' sub.sym || fail "--type subcircuit"
grep '^B 5' mac.sym | awk '{ if (($3 + 2.5) % 20 || ($4 + 2.5) % 20) exit 1 }' || fail "a pin is off the grid of 20"
check "missing netlist" 2 "none.v not found" none.v mac.sym --check
check "missing symbol" 2 "none.sym not found" mac.pnl.v none.sym --check
check "--check with --force" 3 "not allowed with" mac.pnl.v mac.sym --check --force

# the file holds one elaborated netlist, anything else is refused instead of guessed
echo 'module helper(input a, output y); endmodule' | cat - mac.pnl.v > two.v
check "two modules" 2 "name one with --top" two.v two.sym
check "two modules with --top" 0 "5 ports of 'mac'" --top mac two.v two.sym
sed 's/^module/(* src = "module fake(x);" *)\nmodule/' mac.pnl.v > attr.v
check "attribute with the word module" 0 "5 ports of 'mac'" attr.v attr.sym
for port in 'input [W-1:0] a' 'input [1:0][7:0] a' 'input pair_t a' 'input logic a [0:1]' 'bus_if.slave a'; do
    echo "module p($port, output y); endmodule" > p.v
    check "port '$port'" 2 "[ERROR]" p.v p.sym
done
[ -e p.sym ] && fail "a symbol was written for RTL that cannot be read"

# sak-pin-reorder.py has to bring a netlist with sorted ports into the order of the symbol
printf '.subckt mac VDD VSS clk_i d_i[0] d_i[1] d_i[2] d_i[3] q_o[0] q_o[1] q_o[2] q_o[3]\nR0 VDD VSS 1\n.ends\n' > mac.spice
tac mac.sym > reversed.sym
sak-pin-reorder.py reversed.sym mac.spice --format spice > out.txt 2>&1 || fail "sak-pin-reorder.py with the symbol"
header=$(sed '/^R0/,$d; s/^+//' mac.spice | xargs)
[ "$header" = ".subckt mac q_o[0] q_o[1] q_o[2] q_o[3] d_i[0] d_i[1] d_i[2] d_i[3] clk_i VSS VDD" ] || fail "pin order of sak-pin-reorder.py"

# ---- RTL symbol ----
# Yosys returns the ports of this module out of order: s_i and s_o have a typedef type, a_i goes to a submodule.
cat > mix.sv <<'EOV'
typedef logic [1:0] pair_t;
module sub #(parameter int W = 1) (input logic [W-1:0] a, output logic [W-1:0] y);
  assign y = a;
endmodule
module mix #(parameter int W = 9) (
  input  pair_t        s_i,
  input  logic         en_i,
  output logic [W-1:0] a_o,
  input  logic [W-1:0] a_i,
  output pair_t        s_o,
  output logic         en_o
);
  sub #(.W(W)) u_sub (.a(a_i), .y(a_o));
  assign s_o  = s_i;
  assign en_o = en_i;
endmodule
EOV
vvp_of() { iverilog -g2012 -s "$1" -o "$1.vvp" "$2" > out.txt 2>&1 || fail "iverilog $1"; }
vvp_of mix mix.sv
check "write the RTL symbol" 0 "6 ports of 'mix' as 6 pins" --rtl mix.vvp mix_rtl.sym
grep -qxF 'format="@name [ @@s_i[1..0] @@en_i @@a_i[8..0] ] [ @@a_o[8..0] @@s_o[1..0] @@en_o ] @symname"' mix_rtl.sym || fail "format of the RTL symbol"
check "check the RTL symbol" 0 "6 pins match the 6 ports" --rtl mix.vvp mix_rtl.sym --check
xschem_keeps mix_rtl.sym

broken "swapped inputs" "format does not match" 's/@@s_i\[1..0\] @@en_i/@@en_i @@s_i[1..0]/' mix_rtl.sym --rtl mix.vvp
broken "bus LSB first" "format does not match" 's/a_i\[8..0\]/a_i[0..8]/g' mix_rtl.sym --rtl mix.vvp
broken "wrong direction" "is dir=out" 's/name=en_i dir=in/name=en_i dir=out/' mix_rtl.sym --rtl mix.vvp
broken "missing pin" "has 0 pins" '/{name=en_i /d' mix_rtl.sym --rtl mix.vvp
broken "extra pin" "is not a port" 's/^B 5 .*{name=en_i .*/&\n&/; s/name=en_i/name=xx_i/2' mix_rtl.sym --rtl mix.vvp
broken "two pins of one port" "has 2 pins" '/{name=en_i /p' mix_rtl.sym --rtl mix.vvp
broken "wrong model" "device_model does not match" 's/mix_rtl.model/max_rtl.model/' mix_rtl.sym --rtl mix.vvp
sed 's/int W = 9/int W = 8/' mix.sv > mix8.sv
iverilog -g2012 -s mix -o mix8.vvp mix8.sv > out.txt 2>&1 || fail "iverilog mix8"
check "bus width changed in the RTL" 1 "@@a_i[7..0]" --rtl mix8.vvp mix_rtl.sym --check

echo 'module rng(input logic [4:1] a, output logic y); assign y = ^a; endmodule' > rng.sv
echo 'module bid(input logic a, inout wire b, output logic y); assign y = a; endmodule' > bid.sv
echo 'module w32(input logic [31:0] a, output logic y); assign y = ^a; endmodule' > w32.sv
echo 'module w33(input logic [32:0] a, output logic y); assign y = ^a; endmodule' > w33.sv
for m in rng bid w32 w33; do vvp_of $m $m.sv; done
check "32 bit port" 0 "2 ports of 'w32'" --rtl w32.vvp w32_rtl.sym
check "33 bit port" 2 "has 33 bits" --rtl w33.vvp w33_rtl.sym
iverilog -g2012 -s w32 -s rng -o roots.vvp w32.sv rng.sv > out.txt 2>&1 || fail "iverilog with two root modules"
check "two root modules" 2 "name one with --top" --rtl roots.vvp roots_rtl.sym
check "two root modules with --top" 0 "2 ports of 'w32'" --rtl --top w32 roots.vvp roots_rtl.sym
check "bus that is not [N:0]" 2 "has the range [4:1]" --rtl rng.vvp rng_rtl.sym
check "inout port" 2 "has inout ports" --rtl bid.vvp bid_rtl.sym

# A pulse walks over the inputs in the order of the symbol, and every output has to follow its own input only.
# All inputs pulse once before: ngspice 47 can lose the first change of a d_cosim output
# (https://sourceforge.net/p/ngspice/bugs/896/), and this test is about the order.
cat > sim.py <<'EOP'
import re
import subprocess
import sys

T = 20e-9
model = sys.argv[1]
text = open("mix_rtl.sym", encoding="utf-8").read()
groups = re.findall(r"\[ ((?:@@\S+ ?)+)\]", re.search(r'format="([^"]*)"', text).group(1))


def nodes(tokens):
    out = []
    for name in tokens.replace("@@", "").split():
        m = re.fullmatch(r"(\w+)\[(\d+)\.\.(\d+)\]", name)
        out += [f"{m[1]}_{i}" for i in range(int(m[2]), int(m[3]) - 1, -1)] if m else [name]
    return out


ins, outs = map(nodes, groups)
deck = ["* walking pulse"]
for i, n in enumerate(ins, 1):
    edges = [(0.2 * T, 1.5), (0.8 * T, 0), ((i + 0.2) * T, 1.5), ((i + 0.8) * T, 0)]
    deck.append(f"V{n} {n} 0 pwl(0 0 " + " ".join(f"{t} {1.5 - v} {t + 1e-11} {v}" for t, v in edges) + ")")
deck += [f"R{n} {n} 0 1meg" for n in outs]
deck += [f"A1 [ {' '.join(ins)} ] [ {' '.join(outs)} ] m", model, ".control"]
deck += ['pre_set auto_bridge_d_in = ( ".model auto_adc adc_bridge(in_low=0.75 in_high=0.75)" "auto_bridge%d [ %s ] [ %s ] auto_adc" )',
         'pre_set auto_bridge_d_out = ( ".model auto_dac dac_bridge(out_low=0 out_high=1.5)" "auto_bridge%d [ %s ] [ %s ] auto_dac" )',
         f"tran 0.5n {(len(ins) + 1) * T}", "set wr_singlescale", "wrdata sim.txt " + " ".join(f"v({n})" for n in outs), ".endc", ".end"]
open("sim.cir", "w", encoding="utf-8").write("\n".join(deck) + "\n")
subprocess.run(["ngspice", "-b", "sim.cir"], check=True)
rows = [[float(x) for x in line.split()] for line in open("sim.txt", encoding="utf-8")]
bad = 0
for i, n in enumerate(ins, 1):
    row = min(rows, key=lambda r: abs(r[0] - (i + 0.6) * T))
    high = [o for o, v in zip(outs, row[1:]) if v > 0.75]
    if high != [n.replace("_i", "_o")]:
        print(f"{n} drives {high or 'nothing'}")
        bad += 1
sys.exit(bad > 0)
EOP
# the RTL has no `timescale, and Icarus Verilog counts in seconds without one
echo '+timescale+1ns/1ps' > timescale.f
iverilog -g2012 -c timescale.f -s mix -o mix.vvp mix.sv > out.txt 2>&1 || fail "iverilog with a timescale"
python3 sim.py '.model m d_cosim simulation="ivlng" sim_args=["mix.vvp"]' > out.txt 2>&1 || fail "simulation with Icarus Verilog: $(grep drives out.txt | tr '\n' ' ')"
# vlnggen of ngspice 47 names a library built from .sv sources only .so
ngspice -- vlnggen -sv --top-module mix mix.sv > out.txt 2>&1
[ -f mix.so ] || mv .so mix.so 2>> out.txt || fail "vlnggen"
rm -f sim.txt
python3 sim.py '.model m d_cosim simulation="./mix.so"' > out.txt 2>&1 || fail "simulation with Verilator: $(grep drives out.txt | tr '\n' ' ')"

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-verilog2sym.py> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-verilog2sym.py> passed."
    exit 0
fi
