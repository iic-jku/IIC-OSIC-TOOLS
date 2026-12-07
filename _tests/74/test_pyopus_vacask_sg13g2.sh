#!/bin/bash
# SPDX-FileCopyrightText: 2026 Harald Pretl and Simon Dorrer
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test PyOPUS with VACASK and ihp-sg13g2 on MPI workers: the Miller OTA of the
# PyOPUS demo design/miller-vacask-ihp in two corners under mpirun. This needs
# mpi4py (pyopus.parallel.mpi fails at import without it) and a
# PARALLEL_MIRRORED_STORAGE that covers $DESIGNS and the run dir (PyOPUS
# defaults to $HOME). An IIC_TEST_RUNDIR outside its entries fails the test.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/74
LOG=$WORKDIR/pyopus.log
DEMO=$TOOLS/pyopus/demo/design/miller-vacask-ihp

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null

# Every VACASK run would start one OpenBLAS thread per core (up to 64), which
# took 25 times the CPU time of one thread on a 72-core host
# (https://codeberg.org/arpadbuermen/PyOPUS/issues/15)
export OPENBLAS_NUM_THREADS=1

# The demo's .vacaskrc.toml points VACASK at the PDK's VACASK models
cp "$DEMO"/definitions.py "$DEMO"/miller.inc "$DEMO"/topdc.inc "$DEMO"/toprr.inc "$DEMO"/.vacaskrc.toml . || ERROR=1

cat > pyopus_vacask.py <<'EOF'
import os
import sys
import traceback

import numpy as np

from definitions import designParams, heads, analyses, measures, variables
from pyopus.evaluator.performance import PerformanceEvaluator
from pyopus.parallel.base import translateToAbstractPath
from pyopus.parallel.cooperative import cOS
from pyopus.parallel.mpi import MPI

NP = 3


def value(result):
    return float(np.ravel(result)[0])


def main():
    errors = []
    try:
        translateToAbstractPath(os.environ["DESIGNS"])
    except Exception as e:
        errors.append(f"$DESIGNS is not usable for MPI runs: {e}")

    # Hidden files are not matched by '*', so .vacaskrc.toml is listed explicitly
    cOS.setVM(MPI(mirrorMap={"*": ".", ".vacaskrc.toml": "."}))
    if cOS.slots() != NP:
        errors.append(f"{cOS.slots()} MPI slots, expected {NP}")

    corners = {
        "nom": {"modules": ["tt"], "params": {"vdd": 1.2, "temperature": 25}},
        "ff_cold": {"modules": ["ff"], "params": {"vdd": 1.32, "temperature": 0}},
    }
    design = {name: desc["init"] for name, desc in designParams.items()}
    pe = PerformanceEvaluator(heads, analyses, measures, corners,
                              variables=variables, storeResults=True, debug=0)
    try:
        pe(design)
        print(pe.formatResults(nMeasureName=10, nCornerName=10))

        for name in measures:
            for corner in corners:
                if pe.results[name][corner] is None:
                    errors.append(f"{name} not evaluated in corner {corner}")

        # Supply current: the bias plus the tail and output mirrors, scaled by
        # their m*W/L against the reference. 5 % covers their different Vds,
        # which moved it by -4 % to +4 % over nine corners.
        p = heads["vacask"]["params"]
        ref = p["mirr_m"] * design["mirr_w"] / design["mirr_l"]
        tail = p["mirr_md"] * design["mirr_wd"] / design["mirr_ld"]
        out = p["mirr_mo"] * design["mirr_wo"] / design["mirr_l"]
        isup_ref = p["ibias"] * (1 + (tail + out) / ref)
        # Inverting gain of 1 in the bench, so the output sits near 0 V
        lo, hi = measures["out_op"]["lower"], measures["out_op"]["upper"]
        for corner in corners:
            isup, out_op = pe.results["isup"][corner], pe.results["out_op"][corner]
            if isup is not None and abs(value(isup) / isup_ref - 1) > 0.05:
                errors.append(f"isup {value(isup):.4g} A in {corner}, expected {isup_ref:.4g} A")
            if out_op is not None and not lo <= value(out_op) <= hi:
                errors.append(f"out_op {value(out_op):.4g} V in {corner}, outside [{lo}, {hi}]")

        # Host None marks a result computed by this rank, not by a worker
        if not any(host is not None for host, _ in pe.resFiles):
            errors.append("no simulation ran on an MPI worker")
        pe.deleteResultFiles()
    finally:
        pe.finalize()
    cOS.finalize()
    return errors


if __name__ == "__main__":
    try:
        errors = main()
    except BaseException:
        # The MPI workers keep waiting for jobs after an exception here, and
        # the job would hang, so end every rank
        # (https://codeberg.org/arpadbuermen/PyOPUS/issues/15)
        traceback.print_exc()
        sys.stdout.flush()
        from mpi4py import MPI as mpi
        mpi.COMM_WORLD.Abort(1)
    for e in errors:
        print(f"[ERROR] {e}")
    if not errors:
        print("PYOPUS_VACASK_OK")
EOF

timeout 900 mpirun --oversubscribe -n 3 python3 -u pyopus_vacask.py < /dev/null > "$LOG" 2>&1 || ERROR=1
grep -q PYOPUS_VACASK_OK "$LOG" || ERROR=1

if [ "$DEBUG" = 1 ]; then
    cat "$LOG"
fi

if [ $ERROR -eq 1 ]; then
    grep -E '^\[ERROR\]|Error|mpirun' "$LOG" | head -n 10
    echo "[ERROR] Test <PyOPUS with VACASK and ihp-sg13g2> FAILED."
    exit 1
else
    echo "[INFO] Test <PyOPUS with VACASK and ihp-sg13g2> passed."
    exit 0
fi
