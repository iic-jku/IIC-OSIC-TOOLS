#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Run layout and netlist tools that no other test runs directly: irsim, cvc_rv, padring, vlog2Verilog, vlog2Spice, fasthenry and fastercap.
# The results are compared with values that follow from the input by hand.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
TEST_NAME="layout and netlist tools"
WORKDIR=${RUNS_DIR}/${RAND}/120
mkdir -p "$WORKDIR" && cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1, see <$WORKDIR>."
    ERROR=1
}

ok() {
    [ "$DEBUG" = 1 ] && echo "[INFO] $1"
    return 0
}

# near <value> <expected> <relative tolerance>
near() {
    awk -v v="$1" -v r="$2" -v t="$3" 'BEGIN { d = v - r; if (d < 0) d = -d; exit !(v != "" && d <= t * r) }'
}

# irsim: an inverter. IRSIM rejects the -noconsole that its start script passes on, so start the program behind it. It needs a display.
cat > inv.sim << 'EOF'
| units: 100 tech: scmos format: MIT
p in Vdd out 2 8 0 0
n in Gnd out 2 4 0 0
EOF
printf 'h Vdd\nl Gnd\nl in\ns\nd in out\nh in\ns\nd in out\nexit\n' > inv.cmd
IRSIM_WISH=/usr/bin/wish CAD_ROOT=$TOOLS/irsim/lib timeout 30 xvfb-run -a "$TOOLS/irsim/lib/irsim/tcl/irsimexec" -- scmos30.prm inv.sim < inv.cmd > irsim.log 2>&1
if grep -q '^in=0 out=1' irsim.log && grep -q '^in=1 out=0' irsim.log; then
    ok "irsim"
else
    fail "irsim does not simulate an inverter"
fi

# cvc_rv: the inverter is clean, the one with an open PMOS gate has a floating gate
printf 'MN nch Vth=0.5\nMP pch Vth=-0.5\n' > models
printf 'VDD power 1.8\nVSS power 0.0\nIN input min@VSS max@VDD\n' > power
for gate in IN FLOAT; do
    cat > "$gate.cdl" << EOF
.SUBCKT inv VDD VSS IN OUT
MP1 OUT $gate VDD VDD pch W=2u L=0.18u
MN1 OUT IN VSS VSS nch W=1u L=0.18u
.ENDS
EOF
    cat > "$gate.cvcrc" << EOF
CVC_TOP = 'inv'
CVC_NETLIST = '$gate.cdl'
CVC_MODE = 'test'
CVC_MODEL_FILE = 'models'
CVC_POWER_FILE = 'power'
CVC_REPORT_FILE = 'cvc_$gate.log'
EOF
    timeout 30 cvc_rv "$gate.cvcrc" > "cvc_$gate.out" 2>&1 < /dev/null
done
if grep -q 'CVC: Total: *0' cvc_IN.log && grep -qE 'CVC: HI-Z Inputs: *[1-9]' cvc_FLOAT.log; then
    ok "cvc_rv"
else
    fail "cvc_rv does not tell an inverter from one with a floating gate"
fi

# padring: every pad of the configuration is placed once, and the corner cells sit in the corners
cat > ring.cfg << 'EOF'
DESIGN chip ;
AREA 1000 1000 ;
GRID 1 ;
CORNER c_ne NE sg13g2_Corner ;
CORNER c_nw NW sg13g2_Corner ;
CORNER c_se SE sg13g2_Corner ;
CORNER c_sw SW sg13g2_Corner ;
PAD vdd N sg13g2_IOPadVdd ;
PAD vss S sg13g2_IOPadVss ;
PAD in1 W sg13g2_IOPadIn ;
PAD out1 E sg13g2_IOPadOut4mA ;
EOF
timeout 60 padring -L "$PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_io/lef/sg13g2_io.lef" --def ring.def -o ring.gds --filler sg13g2_Filler ring.cfg > padring.log 2>&1
if [ "$(grep -cE '^ *- (c_ne|c_nw|c_se|c_sw|vdd|vss|in1|out1) ' ring.def 2> /dev/null)" = 8 ] && grep -A1 '^ *- c_sw ' ring.def | grep -q 'PLACED ( 0 0 )' && [ -s ring.gds ]; then
    ok "padring"
else
    fail "padring does not place the pads and corners"
fi

# vlog2Verilog adds the power pins, vlog2Spice turns the result into a subcircuit (both from qflow)
cat > buf.v << 'EOF'
module buf2 (a, y);
  input a;
  output y;
  wire n;
  sg13g2_inv_1 u1 (
    .A(a),
    .Y(n)
  );
  sg13g2_inv_1 u2 (
    .A(n),
    .Y(y)
  );
endmodule
EOF
LIB=$PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_stdcell
timeout 60 vlog2Verilog -l "$LIB/lef/sg13g2_stdcell.lef" -v VDD -g VSS -o buf_pwr.v buf.v > qflow.log 2>&1
timeout 60 vlog2Spice -i -l "$LIB/spice/sg13g2_stdcell.spice" -o buf.spice buf_pwr.v >> qflow.log 2>&1
if [ "$(grep -c '\.VDD(VDD)' buf_pwr.v 2> /dev/null)" = 2 ] && [ "$(grep -cE '^Xu[12] .* sg13g2_inv_1' buf.spice 2> /dev/null)" = 2 ]; then
    ok "vlog2Verilog and vlog2Spice"
else
    fail "vlog2Verilog or vlog2Spice do not convert a netlist of two inverters"
fi

# fasthenry: a wire of 1000 um x 10 um x 10 um has 0.1724 Ohm (copper) and 1.02 nH, from L = 0.2 nH/mm * l * (ln(2 l / (w + t)) + 0.5)
cat > wire.inp << 'EOF'
* wire
.units um
.default sigma=5.8e1
N1 x=0 y=0 z=0
N2 x=1000 y=0 z=0
E1 N1 N2 w=10 h=10
.external N1 N2
.freq fmin=1e6 fmax=1e6 ndec=1
.end
EOF
timeout 60 fasthenry wire.inp > fasthenry.log 2>&1
read -r RES IND << EOF
$(awk '/^Impedance matrix/ { getline; sub(/j/, "", $2); printf "%s %.5g\n", $1, $2 / (2 * 3.14159265 * 1e6) }' Zc.mat 2> /dev/null)
EOF
if near "$RES" 0.1724 0.01 && near "$IND" 1.021e-9 0.02; then
    ok "fasthenry: $RES Ohm, $IND H"
else
    fail "fasthenry gives <$RES> Ohm and <$IND> H for a wire of 0.1724 Ohm and 1.021 nH"
fi

# fastercap: a cube of 1 m has 0.6607 * 4 pi epsilon_0 * 1 m = 73.5 pF
cat > cube.qui << 'EOF'
0 unit cube
Q cube 0 0 0 1 0 0 1 1 0 0 1 0
Q cube 0 0 1 1 0 1 1 1 1 0 1 1
Q cube 0 0 0 1 0 0 1 0 1 0 0 1
Q cube 0 1 0 1 1 0 1 1 1 0 1 1
Q cube 0 0 0 0 1 0 0 1 1 0 0 1
Q cube 1 0 0 1 1 0 1 1 1 1 0 1
EOF
timeout 60 fastercap cube.qui -b -a0.01 > fastercap.log 2>&1
CAP=$(awk '$1 == "cube" && NF == 2 { c = $2 } END { print c }' fastercap.log)
if near "$CAP" 73.5e-12 0.03; then
    ok "fastercap: $CAP F"
else
    fail "fastercap gives <$CAP> F for a cube of 73.5 pF"
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <$TEST_NAME> FAILED."
    exit 1
else
    echo "[INFO] Test <$TEST_NAME> passed."
    exit 0
fi
