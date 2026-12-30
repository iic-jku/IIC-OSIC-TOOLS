#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=${RUNS_DIR}/${RAND}/106
LOG=$WORKDIR/mom25d.log

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1
export MPLBACKEND=Agg
export MPLCONFIGDIR="$WORKDIR/matplotlib"
# ezdxf and numba write their caches below XDG_CACHE_HOME
export XDG_CACHE_HOME="$WORKDIR/cache"
# The runner starts many tests at once
export MOM25D_THREADS=2 OPENBLAS_NUM_THREADS=2

ERROR=0
python3 "$DIR/check_mom25d.py" > "$LOG" 2>&1 || ERROR=1
if [ "${DEBUG:-0}" = "1" ]; then
    cat "$LOG"
fi

if [ "$ERROR" -ne 0 ]; then
    echo "[ERROR] Test <mom25d> FAILED. Check $LOG for details."
    exit 1
fi
echo "[INFO] Test <mom25d> passed."
