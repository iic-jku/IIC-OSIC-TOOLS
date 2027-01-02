#!/bin/bash
# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if ngspice simulates devices of ihp-sg13g2 (also checks the PSP OSDI model), sky130A and gf180mcuD, and if one or more results per netlist are within 1 % of their reference.
#
# The references are results of the models, not measurements, so the test only detects a change. A deliberate change of a model needs a new reference. Test 113 checks more devices of the IHP PDKs, also in Xyce and VACASK.
#
# DEBUG=1 prints every value.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/005

# simulate <netlist> <name=reference>...: run the netlist and compare the values it prints
simulate() {
    local deck=$1 ref name value
    shift
    if ! ngspice --rawfile="$deck.raw" --output="$deck.log" -b "$DIR/$PDK_NAME/$deck.spice" > /dev/null 2>&1; then
        echo "[ERROR] ngspice failed for $PDK_NAME/$deck, see <$PWD/$deck.log>."
        ERROR=1
        return
    fi
    for ref in "$@"; do
        name=${ref%=*}
        value=$(awk -v n="$name" '$1 == n && $2 == "=" { v = $3 } END { print v }' "$deck.log")
        if ! awk -v v="$value" -v r="${ref##*=}" 'BEGIN { d = v - r; if (d < 0) d = -d; if (r < 0) r = -r; exit !(v != "" && d <= 0.01 * r) }'; then
            echo "[ERROR] $PDK_NAME/$deck: $name is <$value>, expected ${ref##*=} within 1 %."
            ERROR=1
        elif [ "$DEBUG" = 1 ]; then
            echo "[INFO] $PDK_NAME/$deck: $name = $value"
        fi
    done
}

# use_pdk <pdk>: switch the PDK and enter a work directory of its own
use_pdk() {
    PDK_NAME=$1
    mkdir -p "$WORKDIR/$PDK_NAME" && cd "$WORKDIR/$PDK_NAME" || exit 1
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$PDK_NAME" > /dev/null
}

use_pdk ihp-sg13g2
simulate dc_hbt_13g2 "i(vc)=7.322e-04"
simulate dc_hv_nmos  "i(vd)=4.836e-06"
simulate dc_hv_pmos  "i(vd)=-1.162e-06"
simulate dc_lv_nmos  "i(vd)=8.072e-05"
simulate dc_lv_pmos  "i(vd)=-1.490e-05"

use_pdk sky130A
simulate ngspice_nmos   "i(vd1)=5.713e-04" "i(vd2)=5.009e-04" "i(vd5)=5.218e-03"
simulate ngspice_pmos   "i(vd1)=1.710e-04" "i(vd2)=2.007e-04" "i(vd4)=7.203e-04"
simulate ngspice_analog "v(out)=1.168" "v(out2)=0.9702"
simulate ngspice_boris  "@m.xm1a.msky130_fd_pr__nfet_01v8_lvt[gm]=1.028e-02" "@m.xm1a.msky130_fd_pr__nfet_01v8_lvt[cgg]=9.991e-14"

use_pdk gf180mcuD
simulate inv_tb "vsw=1.525"

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <ngspice with ihp-sg13g2, sky130A and gf180mcuD> FAILED."
    exit 1
else
    echo "[INFO] Test <ngspice with ihp-sg13g2, sky130A and gf180mcuD> passed."
    exit 0
fi
