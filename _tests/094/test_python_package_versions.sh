#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Patrick Fath
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the Python package version list: /tool_metadata_python.txt exists and
# equals the packages installed for the system Python.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/094
LIST=${IIC_PYTHON_VERSION_LIST:-/tool_metadata_python.txt}

mkdir -p "$WORKDIR"

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

if [ -s "$LIST" ]; then
    # Every line is name==version
    grep -vEq '^[A-Za-z0-9._-]+==[^[:space:]]+$' "$LIST" && fail "$LIST has a line that is not name==version."
    # The list is the one of the installed packages
    python3 -m pip list --format=freeze --disable-pip-version-check 2> /dev/null | LC_ALL=C sort > "$WORKDIR/installed.txt"
    LC_ALL=C sort "$LIST" > "$WORKDIR/listed.txt"
    diff "$WORKDIR/listed.txt" "$WORKDIR/installed.txt" > "$WORKDIR/diff.log" 2>&1 || fail "$LIST differs from the installed Python packages."
    # A package that designs rely on is listed
    grep -q '^cocotb==' "$LIST" || fail "$LIST does not list cocotb."
else
    fail "$LIST is missing or empty."
fi

# Plain data files, readable for every user
[ -z "$(find -L /tool_metadata.yml "$LIST" -not -perm 644 2>&1)" ] || fail "/tool_metadata.yml or $LIST does not have mode 644."

if [ "${DEBUG:-0}" = "1" ] && [ -f "$WORKDIR/diff.log" ]; then
    cat "$WORKDIR/diff.log"
fi

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <Python package version list> FAILED."
    exit 1
else
    echo "[INFO] Test <Python package version list> passed."
    exit 0
fi
