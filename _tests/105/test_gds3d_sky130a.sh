#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Check that sky130A has the techfile that the wrapper sak/gds3d.sh passes to
# GDS3D. It was missing for several releases, hidden by the PDK layer of the
# image. The viewer itself needs a display and is not started.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}
TMP=${RUNS_DIR}/${RAND}/105
mkdir -p "$TMP"

TECHFILE="$PDK_ROOT/sky130A/libs.tech/gds3d/gds3d_tech.txt"
FAILED=0

if ! command -v GDS3D > /dev/null 2>&1; then
    echo "[ERROR] GDS3D is not in PATH."
    FAILED=1
fi
if ! grep -q 'libs.tech/gds3d/gds3d_tech.txt' "$TOOLS/sak/gds3d.sh"; then
    echo "[ERROR] sak/gds3d.sh does not use libs.tech/gds3d/gds3d_tech.txt, adapt this test."
    FAILED=1
fi
if [ ! -r "$TECHFILE" ]; then
    echo "[ERROR] <$TECHFILE> is missing."
    FAILED=1
elif [ "$(grep -c '^LayerStart' "$TECHFILE")" -lt 5 ]; then
    echo "[ERROR] <$TECHFILE> defines fewer than 5 layers."
    FAILED=1
fi

if [ $FAILED -ne 0 ]; then
    echo "[ERROR] Test <GDS3D techfile of sky130A> FAILED."
    exit 1
fi
echo "[INFO] Test <GDS3D techfile of sky130A> passed."
exit 0
