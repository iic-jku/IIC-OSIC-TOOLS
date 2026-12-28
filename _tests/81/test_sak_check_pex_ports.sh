#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if sak-check-pex-ports.py finds the ports that a parasitic extraction left unconnected, and passes netlists
# whose ports are open for a good reason.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/81
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
PEX=${SAK_CHECK_PEX_PORTS:-sak-check-pex-ports.py}

# check <name> <expected exit> <text the output has to contain> <arguments...>
check() {
    local name=$1 want=$2 text=$3 rc
    shift 3
    "$PEX" "$@" > out.txt 2>&1
    rc=$?
    if [ $rc -ne "$want" ] || ! grep -qF -- "$text" out.txt; then
        echo "[ERROR] $name: exit code $rc, expected $want and '$text'"
        [ -n "$DEBUG" ] && cat out.txt
        ERROR=1
    fi
}

# an inverter with the resistance fragments of Magic extresist and a continuation line
cat > good.spice <<'EOS'
* extracted inverter
.subckt inv A Y VDD
+ VSS
X0 Y.t0 A.t0 VSS.t0 VSS.t1 nmos w=1 l=0.13
X1 Y.t1 A.t1 VDD.t0 VDD.t1 pmos w=2 l=0.13
R0 A A.t0 10
R1 A A.t1 10
R2 Y Y.t0 5
R3 Y.t0 Y.t1 5
R4 VDD VDD.t0 1
R5 VDD.t0 VDD.t1 1
R6 VSS VSS.t0 1
R7 VSS.t0 VSS.t1 1
C0 A Y 1f
.ends
EOS
check "connected ports" 0 "All ports are connected." good.spice
check "verbose" 0 "inv: 4 ports, 11 elements, 8 resistors" -v good.spice

sed 's/^R6 VSS VSS.t0/R6 VSS.n9 VSS.t0/' good.spice > unused.spice
check "port without an element" 1 "declares port 'VSS', but no element" unused.spice

sed 's/^R4 VDD VDD.t0 1/C4 VDD VDD.t0 1f/' good.spice > split.spice
check "port cut off from its fragments" 1 "none of them is connected to port 'VDD'" split.spice

# the bulk of both fingers sits on a node that nothing drives, while SUB only has a capacitor
cat > lost.spice <<'EOS'
.subckt dev D G S SUB
X0 D G S w_1# nmos
X1 D G S w_1# nmos
C0 SUB D 1f
.ends
EOS
check "lost connection" 1 "port 'SUB' of subcircuit 'dev' reaches no device" lost.spice
check "port open on purpose" 0 "All ports are connected." --open-port SUB lost.spice
check "another port open on purpose" 1 "port 'SUB' of subcircuit 'dev'" --open-port G lost.spice

# without a floating device terminal a port that reaches no device is fine, as the well of an isolated device
sed 's/w_1#/S/' lost.spice > well.spice
check "port of a well" 0 "All ports are connected." well.spice

check "one bad netlist of two" 1 "1 problem(s) found" good.spice lost.spice

# the spelling of kpex: upper case, $ in the names, parameters on the .SUBCKT line, blanks around "=", inline comments
cat > kpex.spice <<'EOS'
* Created by KLayout
.SUBCKT TOP IN OUT VDD VSS WELL PARAMS: M = 1
* VSS VSS.P1.nSD in a comment is no element
X$1 OUT.P1.nSD IN.P1.Poly VSS.P1.nSD VSS.P1.nSD NMOS W = 1U L = 0.13U ; R$9 VSS VSS.P1.nSD 1
X$2 OUT.P1.nSD IN.P1.Poly VDD.P1.pSD VDD.P1.pSD PMOS W = 2U L = 0.13U $ comment
R$1 IN IN.P1.Poly 10 RPOLY
R$2 out OUT.P1.nSD 5
R$3 VDD VDD.P1.pSD 1
R$4 VSS VSS.P1.nSD 1
L$1 IN N1 1n
L$2 N1 IN 1n
K$1 L$1 L$2 0.9
C$1 WELL OUT 1f
.ENDS TOP
EOS
check "kpex netlist" 0 "All ports are connected." kpex.spice
sed '/^R\$4/d' kpex.spice > kpex_bad.spice
check "kpex netlist with a lost supply" 1 "declares port 'VSS', but no element" kpex_bad.spice
sed '/^\.ENDS/d' kpex.spice > cut.spice
check "truncated netlist" 2 "ends inside subcircuit 'TOP'" cut.spice
printf '.subckt res A B SUB\nR1 A B SUB rppd w=1\n.ends\n' > res.spice
check "resistor with a substrate node" 0 "All ports are connected." res.spice

# an empty shell is a finding, a black box that the circuit instantiates is not
printf '.subckt stub A B\n.ends\n' > stub.spice
check "empty extraction" 1 "subcircuit 'stub' has 2 ports, but no element" stub.spice
sed '/^C0/a X2 A Y stub' good.spice | cat stub.spice - > box.spice
check "instantiated black box" 0 "All ports are connected." box.spice
check "empty cell next to a circuit" 1 "subcircuit 'stub'" stub.spice good.spice
check "findings of every netlist" 1 "port 'SUB' of subcircuit 'dev'" lost.spice stub.spice
check "missing netlist" 2 "none.spice" none.spice
check "findings next to a missing netlist" 2 "port 'SUB' of subcircuit 'dev'" lost.spice none.spice
check "unknown option" 3 "unrecognized arguments" --nope good.spice

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-check-pex-ports.py> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-check-pex-ports.py> passed."
    exit 0
fi
