#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the VACASK model conversion of both IHP PDKs.
#
# install_ihp.sh and install_ihp_cmos5l.sh convert the PDKs' ngspice models for
# VACASK with upstream's converters, which name the files they convert and patch
# in hardcoded tables, while the PDKs are installed unpinned. A corner section
# that includes a file the converter skipped, or a model file it mistranslates,
# only fails once a deck loads that very section. Several shipped that way:
# dio_tt_stat of ihp-sg13g2 ("File not found." on
# sg13g2_dschottky_nbl1_stat.lib), every mos_*_mismatch section of
# cornerMOShv.lib in both PDKs (a syntax error on "stuac=1 40=1"), and every
# cornerMOSCAP.lib section of ihp-sg13cmos5l ("Parameter redefinition." of
# swsoa), while ihp-sg13g2 had no MOSCAP in VACASK at all.
# So this loads every section of every converted corner file of both PDKs and
# the include set of the xschem "Add VACASK models symbol" menu entry, then
# checks devices against ngspice: the Schottky diode of ihp-sg13g2 in dio_tt
# and dio_tt_stat, and the n-type MOS capacitor, both MoM capacitors and the
# HV MOS varactor of both PDKs (ihp-sg13g2 shipped cap_cmomi and cap_cmomf
# without their OSDI, and sg13_hv_svaricap with a v() call VACASK rejects).
# For ihp-sg13g2 it also compares the HBTs npn13G2l and npn13G2v, with the
# emitter length given as el (as xschem does) and as le. VACASK rejected el.
# Symbols that xschem netlists are an antenna diode in breakdown, a MOS with
# body=GND and lvsres, whose values or names the converters lost.
# The cell libraries of both PDKs have to load with the settings of the image,
# which named only those of ihp-sg13g2.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}

FAILED=0
WORKDIR=${RUNS_DIR}/${RAND}/036

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# Succeeds if $1 is within the relative limit $3 of the (positive) reference $2.
within() {
    awk -v got="$1" -v ref="$2" -v limit="$3" \
        'BEGIN {exit !(got != "" && ref > 0 && (got - ref) / ref < limit && (ref - got) / ref < limit)}'
}

# Compares the VACASK result (a line "RESULT <value>" from the deck's
# postprocessing) with the ngspice one (a line "result = <value>"). The fourth
# argument is the relative limit, 0.1 % by default.
compare() {
    local what=$1 spice=$2 sim=$3 limit=${4:-1e-3} ref got
    ref=$(ngspice -b "$spice" 2>/dev/null | awk '/^result = / {print $3}')
    got=$(vacask --extra-tomlfile "$VACASKRC" "$sim" 2>&1 | awk '/^RESULT / {print $2}')
    if within "$got" "$ref" "$limit"; then
        [ "$DEBUG" = 1 ] && echo "[INFO] $pdk $what: VACASK $got, ngspice $ref"
    else
        echo "[ERROR] $pdk $what: VACASK '$got', ngspice '$ref'"
        FAILED=1
    fi
}

for pdk in ihp-sg13g2 ihp-sg13cmos5l; do
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$pdk" > /dev/null
    VACASKRC="$PDKPATH/libs.tech/vacask/.vacaskrc.toml"
    MODELS="$PDKPATH/libs.tech/vacask/models"
    COMMON=("$MODELS"/*_vacask_common.lib)
    COMMON=$(basename "${COMMON[0]}")

    # 1. Every section of every corner file loads.
    SECTIONS=0
    for corner in "$MODELS"/corner*.lib; do
        [ -f "$corner" ] || continue
        for section in $(sed -n 's/^section[[:space:]]\+\([^[:space:]]\+\).*/\1/p' "$corner"); do
            SECTIONS=$((SECTIONS + 1))
            cat > section.sim << EOF
$(basename "$corner") section $section

include "$COMMON"
include "$(basename "$corner")" section=$section

model v vsource
v1 (a 0) v dc=1

control
  analysis op1 op
endc
EOF
            if ! vacask --no-output --extra-tomlfile "$VACASKRC" section.sim > section.log 2>&1; then
                echo "[ERROR] $pdk: $(basename "$corner") section $section does not load in VACASK:"
                grep -A3 -E "error|not found|redefinition" section.log | head -6
                FAILED=1
            fi
        done
    done
    if [ "$SECTIONS" -eq 0 ]; then
        echo "[ERROR] $pdk: no corner sections found in $MODELS"
        FAILED=1
    elif [ "$DEBUG" = 1 ]; then
        echo "[INFO] $pdk: $SECTIONS corner sections checked."
    fi

    # 2. The include set the xschem "Add VACASK models symbol" menu entry places
    # loads as a whole, and lists the corners the image adds to it.
    awk '/^name=Libs_VACASK/ {f = 1} f && /^value="$/ {v = 1; next} v && /^"$/ {exit} v {print}' \
        "$PDKPATH/libs.tech/xschem/xschem-vacask" | sed 's/\\"/"/g' > menu.inc
    for corner in cornerDIO.lib cornerMOSCAP.lib; do
        if ! grep -q "\"$corner\"" menu.inc; then
            echo "[ERROR] $pdk: $corner is missing from the xschem VACASK menu."
            FAILED=1
        fi
    done
    cat > menu.sim << EOF
xschem VACASK models symbol

$(cat menu.inc)

model v vsource
v1 (a 0) v dc=1

control
  analysis op1 op
endc
EOF
    if ! vacask --no-output --extra-tomlfile "$VACASKRC" menu.sim > menu.log 2>&1; then
        echo "[ERROR] $pdk: the xschem VACASK models symbol does not load in VACASK:"
        grep -A3 -E "error|not found|redefinition" menu.log | head -6
        FAILED=1
    fi

    # The standard and IO cell libraries load with the settings of the image
    # (/headless/.vacaskrc.toml), so without the file of the PDK.
    for library in stdcell io; do
        cat > cells.sim << EOF
${pdk#ihp-}_$library.inc

include "$COMMON"
include "${pdk#ihp-}_$library.inc"

model v vsource
v1 (a 0) v dc=1

control
  analysis op1 op
endc
EOF
        if ! HOME=/headless vacask --no-output cells.sim > cells.log 2>&1; then
            echo "[ERROR] $pdk: ${pdk#ihp-}_$library.inc does not load in VACASK with the settings of the image:"
            grep -A3 -E "error|not found|redefinition" cells.log | head -6
            FAILED=1
        fi
    done

    # 3. The n-type MOS capacitor has the same capacitance in VACASK and ngspice.
    cat > moscap.spice << EOF
* sg13_moscap_n capacitance
.lib cornerMOSCAP.lib moscap_tt
v1 g 0 dc 1 ac 1
x1 g 0 sg13_moscap_n w=1e-5 l=1e-5
.control
ac lin 1 1e6 1e6
let result = -imag(i(v1)) / (2 * pi * 1e6)
print result
.endc
.end
EOF
    cat > moscap.sim << EOF
sg13_moscap_n capacitance

include "$COMMON"
include "cornerMOSCAP.lib" section=moscap_tt

model v vsource
v1 (g 0) v dc=1 mag=1
x1 (g 0) sg13_moscap_n w=1e-5 l=1e-5

control
  analysis ac1 ac from=1e6 to=1e6 mode="lin" points=1
  postprocess(PYTHON, "check.py")
endc

embed "check.py" <<<FILE
import numpy as np
from vacask.rawfile import rawread
plot = rawread("ac1.raw").get()
y = -plot["v1:flow(br)"][0]
print("RESULT %.6e" % (np.imag(y) / (2 * np.pi * np.abs(plot["frequency"][0]))))
>>>FILE
EOF
    compare "sg13_moscap_n capacitance in F" moscap.spice moscap.sim

    # 4. The MoM capacitors have the same capacitance in VACASK and ngspice.
    # Their Verilog-A has to be compiled and loaded for VACASK, and feed=same
    # only works if the converted subckt default of feed is a literal.
    for dev in "cap_cmomi w=5e-6 l=5e-6 mmin=1 mmax=4 feed=same" "cap_cmomf w=5e-6 l=5e-6"; do
        cat > mom.spice << EOF
* ${dev%% *} capacitance
.lib cornerCAP.lib cap_typ
v1 a 0 dc 0 ac 1
x1 a 0 $dev
.control
ac lin 1 1e6 1e6
let result = -imag(i(v1)) / (2 * pi * 1e6)
print result
.endc
.end
EOF
        cat > mom.sim << EOF
${dev%% *} capacitance

include "$COMMON"
include "cornerCAP.lib" section=cap_typ

model v vsource
v1 (a 0) v dc=0 mag=1
x1 (a 0) $dev

control
  analysis ac1 ac from=1e6 to=1e6 mode="lin" points=1
  postprocess(PYTHON, "check.py")
endc

embed "check.py" <<<FILE
import numpy as np
from vacask.rawfile import rawread
plot = rawread("ac1.raw").get()
y = -plot["v1:flow(br)"][0]
print("RESULT %.6e" % (np.imag(y) / (2 * np.pi * np.abs(plot["frequency"][0]))))
>>>FILE
EOF
        compare "${dev%% *} capacitance in F" mom.spice mom.sim
    done

    # 5. The HV MOS varactor has the same capacitance in VACASK and ngspice. Its
    # rww well resistance once used v(2, 4), which VACASK does not know
    # (IHP-GmbH/IHP-Open-PDK#1376). W is biased so the varactor is not at 0 V.
    cat > svaricap.spice << EOF
* sg13_hv_svaricap capacitance
.lib cornerMOShv.lib mos_tt
v1 g 0 dc 0 ac 1
vw w 0 dc 1.2
x1 g w g 0 sg13_hv_svaricap w=9.4e-6 l=8e-7 Nx=10
.control
ac lin 1 1e6 1e6
let result = -imag(i(v1)) / (2 * pi * 1e6)
print result
.endc
.end
EOF
    cat > svaricap.sim << EOF
sg13_hv_svaricap capacitance

include "$COMMON"
include "cornerMOShv.lib" section=mos_tt

model v vsource
v1 (g 0) v dc=0 mag=1
vw (w 0) v dc=1.2
x1 (g w g 0) sg13_hv_svaricap w=9.4e-6 l=8e-7 nx=10

control
  analysis ac1 ac from=1e6 to=1e6 mode="lin" points=1
  postprocess(PYTHON, "check.py")
endc

embed "check.py" <<<FILE
import numpy as np
from vacask.rawfile import rawread
plot = rawread("ac1.raw").get()
y = -plot["v1:flow(br)"][0]
print("RESULT %.6e" % (np.imag(y) / (2 * np.pi * np.abs(plot["frequency"][0]))))
>>>FILE
EOF
    compare "sg13_hv_svaricap capacitance in F" svaricap.spice svaricap.sim

    # 6. Symbols whose value or name got lost in the conversion have the same
    # current in VACASK and ngspice, netlisted by xschem: the breakdown of an
    # antenna diode (level=3, IBV is scaled with the area), a MOS with body=GND
    # (GND is node 0) and lvsres.
    SYMS="$PDKPATH/libs.tech/xschem/${pdk#ihp-}_pr"
    for dev in "dpantenna|m12|0|0|name=D1 model=dpantenna l=5u w=5u spiceprefix=X" \
               "sg13_lv_nmos3|p1|p06|p03|name=M1 l=0.13u w=5u body=GND ng=1 m=1 mm_ok=1 model=sg13_lv_nmos spiceprefix=X" \
               "lvsres|p1|0|0|name=R1 w=1e-6 l=100e-6 spiceprefix=R layer=Metal1 model=lvsres"; do
        IFS='|' read -r sym n1 n2 n3 attr <<< "$dev"
        if [ ! -f "$SYMS/$sym.sym" ]; then
            echo "[ERROR] $pdk: symbol $sym is missing."
            FAILED=1
            continue
        fi
        {
            echo "v {xschem version=3.4.6 file_version=1.2}"
            echo "C {$SYMS/$sym.sym} 0 0 0 0 {$attr}"
            # one net label on each pin, a symbol with four has its substrate at 0
            awk -v nets="$n1 $n2 $n3 0" 'BEGIN {split(nets, net, " ")}
                /^B 5 / {n++; printf "C {devices/lab_pin.sym} %g %g 0 0 {name=p%d sig_type=std_logic lab=%s}\n",
                         ($3 + $5) / 2, ($4 + $6) / 2, n, net[n]}' "$SYMS/$sym.sym"
        } > "$sym.sch"
        for type in spice spectre; do
            rm -f "$sym.$type"
            xschem -s -q -x --rcfile "$PDKPATH/libs.tech/xschem/xschemrc" \
                --tcl "set netlist_dir $WORKDIR; set top_is_subckt 0" \
                --command "xschem set netlist_type $type; xschem netlist" "$sym.sch" > xschem.log 2>&1
            # the element lines only
            grep -i "^[xr]" "$sym.$type" > "$sym.$type.inc"
        done
        cat > "$sym.cir" << EOF
* $sym current
.lib cornerMOSlv.lib mos_tt
.lib cornerDIO.lib dio_tt
v1 p1 0 1
v2 p06 0 0.6
v3 p03 0 0.3
v4 m12 0 -12
$(cat "$sym.spice.inc")
.control
op
let result = abs(i(v1)) + abs(i(v4))
print result
.endc
.end
EOF
        cat > "$sym.sim" << EOF
$sym current

include "$COMMON"
include "cornerMOSlv.lib" section=mos_tt
include "cornerDIO.lib" section=dio_tt

model v vsource
v1 (p1 0) v dc=1
v2 (p06 0) v dc=0.6
v3 (p03 0) v dc=0.3
v4 (m12 0) v dc=-12
$(cat "$sym.spectre.inc")

control
  analysis op1 op
  postprocess(PYTHON, "check.py")
endc

embed "check.py" <<<FILE
from vacask.rawfile import rawread
plot = rawread("op1.raw").get()
print("RESULT %.6e" % (abs(plot["v1:flow(br)"][0]) + abs(plot["v4:flow(br)"][0])))
>>>FILE
EOF
        compare "$sym current in A" "$sym.cir" "$sym.sim"
    done

    # 7. The Schottky diode conducts the same forward current in VACASK and
    # ngspice. VACASK evaluates gauss() at its nominal value outside a Monte
    # Carlo run, so dio_tt_stat has to match dio_tt as well. SG13G2 only, CMOS5L
    # has no Schottky diode.
    [ "$pdk" = ihp-sg13g2 ] || continue
    cat > schottky.spice << EOF
* schottky_nbl1 forward current
.lib cornerDIO.lib dio_tt
v1 a 0 0.3
x1 a 0 0 schottky_nbl1 l=1e-6 w=3e-7
.control
op
let result = -i(v1)
print result
.endc
.end
EOF
    for section in dio_tt dio_tt_stat; do
        cat > schottky.sim << EOF
schottky_nbl1 forward current, section $section

include "$COMMON"
include "cornerDIO.lib" section=$section

model v vsource
v1 (a 0) v dc=0.3
x1 (a 0 0) schottky_nbl1 l=1e-6 w=3e-7

control
  analysis op1 op
  postprocess(PYTHON, "check.py")
endc

embed "check.py" <<<FILE
from vacask.rawfile import rawread
print("RESULT %.6e" % -rawread("op1.raw").get()["v1:flow(br)"][0])
>>>FILE
EOF
        compare "schottky_nbl1 current in A ($section)" schottky.spice schottky.sim
    done

    # 8. The HBTs conduct the same collector current in VACASK and ngspice, with
    # the emitter length as el in um, as le in m and by default. Without
    # fix_vacask_hbt_el.py VACASK stops with "Parameter 'el' not found.". The
    # _5t variants have the thermal node as a fifth pin. ngspice uses its own
    # VBIC model, which differs by 0.24 % for npn13G2v, so the limit is 0.5 %.
    for hbt in npn13G2l npn13G2v npn13G2l_5t npn13G2v_5t; do
        PINS="c b 0 0"
        [[ $hbt = *_5t ]] && PINS="$PINS t"
        for length in "El=1.0" "le=1e-6" ""; do
            cat > hbt.spice << EOF
* $hbt collector current
.lib cornerHBT.lib hbt_typ
vc c 0 1.2
vb b 0 0.85
x1 $PINS $hbt Nx=1 $length
.control
op
let result = -i(vc)
print result
.endc
.end
EOF
            cat > hbt.sim << EOF
$hbt collector current

include "$COMMON"
include "cornerHBT.lib" section=hbt_typ

model v vsource
vc (c 0) v dc=1.2
vb (b 0) v dc=0.85
x1 ($PINS) $hbt nx=1 ${length,,}

control
  analysis op1 op
  postprocess(PYTHON, "check.py")
endc

embed "check.py" <<<FILE
from vacask.rawfile import rawread
print("RESULT %.6e" % -rawread("op1.raw").get()["vc:flow(br)"][0])
>>>FILE
EOF
            compare "$hbt ${length:-default length} current in A" hbt.spice hbt.sim 5e-3
        done
    done
done

if [ $FAILED -eq 1 ]; then
    echo "[ERROR] Test <VACASK model conversion of the IHP PDKs> FAILED."
    exit 1
else
    echo "[INFO] Test <VACASK model conversion of the IHP PDKs> passed."
fi

# Cleanup
rm -f -- "$WORKDIR"/*.raw "$WORKDIR"/*.py
exit 0
