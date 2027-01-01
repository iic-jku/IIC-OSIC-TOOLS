#!/bin/bash
# SPDX-FileCopyrightText: 2024-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if Xyce simulations for SG13G2 PDK run (this also checks the PSP model).

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/011

mkdir -p "$WORKDIR"

# Switch to sg13g2 PDK
# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null
# Run the simulations 
xyce -r "$WORKDIR"/run1.res -plugin "$PDK_ROOT"/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so "$DIR"/dc_hbt_13g2.spice > /dev/null 2>&1 || ERROR=1
xyce -r "$WORKDIR"/run2.res -plugin "$PDK_ROOT"/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so "$DIR"/dc_hv_nmos.spice > /dev/null 2>&1 || ERROR=1
xyce -r "$WORKDIR"/run3.res -plugin "$PDK_ROOT"/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so "$DIR"/dc_hv_pmos.spice > /dev/null 2>&1 || ERROR=1
xyce -r "$WORKDIR"/run4.res -plugin "$PDK_ROOT"/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so "$DIR"/dc_lv_nmos.spice > /dev/null 2>&1 || ERROR=1
xyce -r "$WORKDIR"/run5.res -plugin "$PDK_ROOT"/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_PSP103_VA.so "$DIR"/dc_lv_pmos.spice > /dev/null 2>&1 || ERROR=1
xyce -r "$WORKDIR"/run6.res -plugin "$PDK_ROOT"/ihp-sg13g2/libs.tech/xyce/plugins/Xyce_Plugin_r3_cmc.so "$DIR"/dc_res_temp.spice > /dev/null 2>&1 || ERROR=1
# Remove result files
rm -f "$WORKDIR"/*.res
rm -f "$DIR"/*.spice.res
# Check if there is an error in the log
if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <xyce with ihp-sg13g2> FAILED."
    exit 1
else
    echo "[INFO] Test <xyce with ihp-sg13g2> passed."
    exit 0
fi
