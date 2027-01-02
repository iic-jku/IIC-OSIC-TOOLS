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
WORKDIR=${RUNS_DIR}/${RAND}/081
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

# The node between two devices in series is driven through them, also when the netlist names it the same end of both,
# so the unused pin C passes: two NMOS named the source of both, two PMOS named the drain of both, two resistors.
cat > nand2.spice <<'EOS'
.subckt nand2 A B C Y VDD VSS
X0 Y A VDD VDD PFET w=1 l=0.13
X1 VDD B Y VDD PFET w=1 l=0.13
X2 Y A a_1# VSS NFET w=1 l=0.13
X3 VSS B a_1# VSS NFET w=1 l=0.13
C0 C VSS 0.1f
.ends
EOS
cat > nor2.spice <<'EOS'
.subckt nor2 A B C Y VDD VSS
X0 a_2# A VDD VDD PFET w=2 l=0.13
X1 a_2# B Y VDD PFET w=2 l=0.13
X2 Y A VSS VSS NFET w=1 l=0.13
X3 Y B VSS VSS NFET w=1 l=0.13
C0 C VSS 0.1f
.ends
EOS
cat > divider.spice <<'EOS'
.subckt divider A Y C VSS
X0 a_3# A VSS RES l=20 w=1
X1 a_3# Y VSS RES l=20 w=1
C0 C VSS 0.1f
.ends
EOS
for mos in sg13_lv_nmos:sg13_lv_pmos sky130_fd_pr__nfet_01v8:sky130_fd_pr__pfet_01v8_hvt nfet_03v3:pfet_03v3 nmos:pmos; do
    for cell in nand2 nor2; do
        sed "s/NFET/${mos%:*}/; s/PFET/${mos#*:}/" $cell.spice > series.spice
        check "series MOS of $cell, $mos" 0 "All ports are connected." series.spice
    done
done
sed 's/^X/M/' series.spice > series_m.spice
check "series MOS as M elements" 0 "All ports are connected." series_m.spice
for res in rppd sky130_fd_pr__res_high_po_0p35 ppolyf_u_1k mrdn_hv nplus_u nwell rm1 tm11k efuse; do
    sed "s/RES/$res/" divider.spice > series.spice
    check "series resistors, $res" 0 "All ports are connected." series.spice
done
sed 's/VSS RES/sky130_fd_pr__res_generic_po/' divider.spice > series.spice
check "series resistors with two nodes" 0 "All ports are connected." series.spice
sed 's/NFET/sg13_lv_rfnmos/; s/PFET/sg13_lv_pmos/' nand2.spice > series.spice
check "series RF MOS" 0 "All ports are connected." series.spice

# The limit of the check: a supply cut from the gates it feeds looks like a node between devices in series, once the bulk
# has a pin of its own. A change that finds it again has to pass the series cases above.
cat > supply.spice <<'EOS'
.subckt supply A1 A2 Y1 Y2 VDD NW VSS
X0 Y1 A1 VDD.t0 NW pmos w=1
X1 Y2 A2 VDD.t0 NW pmos w=1
X2 Y1 A1 VSS VSS nmos w=1
X3 Y2 A2 VSS VSS nmos w=1
R0 VDD VDD.n9 10
.ends
EOS
check "supply cut from two gates, a known limit" 0 "All ports are connected." supply.spice

printf '.subckt decap VDD VSS\nX0 VDD VSS cap_nmos_06v0 c_width=1\n.ends\n' > decap.spice
check "MOS capacitor with two nodes" 0 "All ports are connected." decap.spice

# cut_off <name> <port> <subcircuit>: the netlist on stdin has lost the connection of the port
cut_off() {
    cat > cut_off.spice
    check "$1" 1 "port '$2' of subcircuit '$3' reaches no device" cut_off.spice
}
cut_off "pin cut from its gates" B gates <<'EOS'
.subckt gates A B Y VDD VSS
X0 Y A VDD VDD pmos w=1
X1 VDD B.n1 Y VDD pmos w=1
X2 Y A a_1# VSS nmos w=1
X3 VSS B.n2 a_1# VSS nmos w=1
R0 B B.n9 10
.ends
EOS
cut_off "pin cut from the drains of parallel MOS" D parallel <<'EOS'
.subckt parallel D G S VSS
X0 D.t0 G S VSS nmos w=1
X1 D.t0 G S VSS nmos w=1
R0 D D.n9 10
.ends
EOS
cut_off "pin cut from parallel MOS, their sources joined by resistance fragments" D fragments <<'EOS'
.subckt fragments D G S VSS
X0 D.t0 G S.t0 VSS nmos w=1
X1 D.t0 G S.t1 VSS nmos w=1
R1 S S.t0 5
R2 S.t0 S.t1 5
R0 D D.n9 10
.ends
EOS
cut_off "pin cut from the bulk of two MOS with different drains" SUB wells <<'EOS'
.subckt wells A Y1 Y2 S SUB
X0 Y1 A S SUB.t0 nmos w=1
X1 Y2 A S SUB.t0 nmos w=1
R0 SUB SUB.n9 10
.ends
EOS
cut_off "pin cut from the source of one MOS" S source <<'EOS'
.subckt source D G S VSS
X0 D G S.t0 VSS nmos w=1
R0 S S.n9 10
.ends
EOS
cut_off "pin cut from parallel resistors" A strips <<'EOS'
.subckt strips A Y VSS
X0 A.t0 Y VSS rppd w=1
X1 A.t0 Y VSS rppd w=1
R0 A A.n9 10
.ends
EOS
cut_off "pin cut from the bulk of two resistors" SUB tubs <<'EOS'
.subckt tubs A B Y SUB
X0 A Y SUB.t0 rppd w=1
X1 B Y SUB.t0 rppd w=1
R0 SUB SUB.n9 10
.ends
EOS
# cells pass no current between two pins, also when their name holds that of a MOS: a standard cell, a cell of the netlist
cut_off "supply cut from two standard cells" VDD rail <<'EOS'
.subckt rail A1 A2 Y1 Y2 VDD VSS
X0 VDD.t0 A1 Y1 VSS sg13cmos5l_inv_1
X1 VDD.t0 A2 Y2 VSS sg13cmos5l_inv_1
R0 VDD VDD.n9 10
.ends
EOS
for cell in lvl_pmos_shifter efuse_sense; do
    cut_off "supply cut from two cells $cell" VDD cells <<EOS
.subckt cells A1 A2 Y1 Y2 VDD VSS
X0 VDD.t0 A1 Y1 VSS $cell
X1 VDD.t0 A2 Y2 VSS $cell
R0 VDD VDD.n9 10
.ends
EOS
done
cut_off "supply cut from two cells of the netlist" VDD pair <<'EOS'
.subckt nfet_05v0_I02 VDD A Y VSS
X0 Y A VSS VSS nmos w=1
X1 Y A VDD VDD pmos w=1
.ends
.subckt pair A1 A2 Y1 Y2 VDD VSS
X0 VDD.t0 A1 Y1 VSS nfet_05v0_I02
X1 VDD.t0 A2 Y2 VSS nfet_05v0_I02
R0 VDD VDD.n9 10
.ends
EOS
# models with another node order: bulk, drain, gate and source, and drain, gate and substrate
cut_off "well cut from two RF PMOS of sky130" NW rfwell <<'EOS'
.subckt rfwell D1 D2 G1 G2 S NW
X0 NW.t0 D1 G1 S sky130_fd_pr__rf_pfet_01v8_aM02W1p65L0p15
X1 NW.t0 D2 G2 S sky130_fd_pr__rf_pfet_01v8_aM02W1p65L0p15
R0 NW NW.n9 10
.ends
EOS
cut_off "pin cut from two devices with three nodes" D aup <<'EOS'
.subckt aup D G S1 S2
X0 D.t0 G S1 sky130_fd_pr__rf_nfet_20v0_nvt_aup
X1 D.t0 G S2 sky130_fd_pr__rf_nfet_20v0_nvt_aup
R0 D D.n9 10
.ends
EOS
# capacitors in series leave the node between them floating
cut_off "pin cut from two MIM capacitors" A mim <<'EOS'
.subckt mim A B C
X0 A.t0 B cap_cmim w=1
X1 A.t0 C cap_cmim w=1
R0 A A.n9 10
.ends
EOS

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
