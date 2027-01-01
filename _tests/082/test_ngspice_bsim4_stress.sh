#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# BSIM4 4.5 to 4.8 in ngspice keep the STI stress mobility when mulu0 is applied.
# Guards _build/images/ngspice/patches/bsim4-mulu0-stress.patch (issue 546): without it the stressed and the reference transistor carry the same current (ratio 1).

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/082

mkdir -p "$WORKDIR"

for VER in 4.5 4.6 4.7 4.8; do
    sed "s/version=4.8/version=${VER}/" "$DIR"/bsim4_mulu0_stress.cir > "$WORKDIR"/bsim4_${VER}.cir
    ngspice -n -b "$WORKDIR"/bsim4_${VER}.cir > "$WORKDIR"/bsim4_${VER}.log 2>&1
    RATIO=$(awk '/^RATIO/ {print $2}' "$WORKDIR"/bsim4_${VER}.log)
    [ -n "$DEBUG" ] && echo "[INFO] BSIM4 ${VER}: Id(stressed)/Id(reference) = ${RATIO}"
    # the stressed device must carry about 13 % more current (1.129 with the fix, 1.0 without)
    if ! awk -v r="$RATIO" 'BEGIN { exit !(r > 1.1 && r < 1.2) }'; then
        echo "[ERROR] BSIM4 ${VER}: Id(stressed)/Id(reference) = ${RATIO:-none}, expected about 1.129."
        ERROR=1
    fi
done

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <ngspice BSIM4 stress mobility with mulu0> FAILED."
    exit 1
else
    echo "[INFO] Test <ngspice BSIM4 stress mobility with mulu0> passed."
    exit 0
fi
