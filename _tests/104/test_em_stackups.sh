#!/bin/bash
# SPDX-FileCopyrightText: 2026 IIC-OSIC-TOOLS contributors
# SPDX-License-Identifier: Apache-2.0

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}/${RAND}/104
if ! mkdir -p "$WORKDIR" || ! cd "$WORKDIR"; then
    echo "[ERROR] Cannot use $WORKDIR."
    echo "[ERROR] Test <EM stackups> FAILED."
    exit 1
fi

export MPLCONFIGDIR="$PWD/matplotlib"
export OMP_NUM_THREADS=1
if ! python3 -u "$DIR/check_stackups.py" > stackups.log 2>&1; then
    echo "[ERROR] $(tail -n 1 stackups.log)"
    if [ "${DEBUG:-0}" = 1 ]; then
        cat stackups.log
    fi
    echo "[ERROR] Test <EM stackups> FAILED."
    exit 1
fi

if [ "${DEBUG:-0}" = 1 ]; then
    cat stackups.log
fi
echo "[INFO] Test <EM stackups> passed."
