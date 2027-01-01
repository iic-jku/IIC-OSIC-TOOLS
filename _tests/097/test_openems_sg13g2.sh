#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test openEMS with the smallest example of the ihp-sg13g2 openEMS workflow, a
# line between two via ports, up to its S-parameter file. The example needs the
# gds2openEMS package.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/097
DEBUG=${DEBUG:-0}

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

MODEL=run_line_viaport

# Switch to sg13g2 PDK
# shellcheck source=/dev/null
source sak-pdk-script.sh ihp-sg13g2 > /dev/null

fail() {
    echo "[ERROR] $1"
    echo "[ERROR] Test <openEMS with ihp-sg13g2> FAILED."
    exit 1
}

# The example reads the stackup from ../XML_stackup and writes next to itself
OPENEMS_DIR=$PDK_ROOT/$PDK/libs.tech/openems
mkdir -p workflow
if ! cp -R "$OPENEMS_DIR/XML_stackup" . || ! cp "$OPENEMS_DIR/workflow/$MODEL.py" "$OPENEMS_DIR/workflow/line_simple_viaport.gds" workflow/; then
    fail "The openEMS example $OPENEMS_DIR/workflow/$MODEL.py is incomplete."
fi
cd workflow || exit 1

# The example only opens the model in the viewer. no_gui skips the viewer and runs the solver.
sed -i "s/^settings\['preview_only'\] = True.*/settings['preview_only'] = False\nsettings['no_gui'] = True/" "$MODEL.py"
grep -q "^settings\['no_gui'\] = True" "$MODEL.py" || fail "Cannot switch off the viewer in $MODEL.py, the example has changed."

if ! MPLBACKEND=Agg timeout 1200 python3 "$MODEL.py" > openems.log 2>&1 < /dev/null; then
    tail -n 20 openems.log
    fail "The openEMS example $MODEL.py failed."
fi
[ "$DEBUG" = 1 ] && cat openems.log

S2P=output/${MODEL}_data/$MODEL.s2p
[ -s "$S2P" ] || fail "openEMS wrote no S-parameters ($S2P)."

# A short 50 Ohm line with little loss and reflection
python3 - "$S2P" << 'EOF' || fail "The S-parameters of the line are wrong."
import sys

import skrf

line = skrf.Network(sys.argv[1])["10GHz"]
s11, s21 = abs(line.s[0, 0, 0]), abs(line.s[0, 1, 0])
print(f"[INFO] Line at 10 GHz: |S11| = {s11:.3f}, |S21| = {s21:.3f}")
sys.exit(not (s11 < 0.1 and 0.9 < s21 <= 1.0))
EOF

echo "[INFO] Test <openEMS with ihp-sg13g2> passed."
