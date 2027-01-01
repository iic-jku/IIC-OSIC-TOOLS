#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test the access rights in the image: every user can read the tools, the PDKs
# and the shared data, and only the intended places are writable for everyone.
# COPY keeps the modes of the build context, so a strict umask on the build host
# ends up in the image.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

WORKDIR=${RUNS_DIR}/${RAND}/099
ERROR=0

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

check() {
    if [ -s "$1" ]; then
        echo "[ERROR] $2 ($(wc -l < "$1") paths):"
        head -n 10 "$1"
        ERROR=1
    fi
}

DIRS=(/foss/tools /foss/pdks /foss/examples /dockerstartup /usr/share /etc/profile.d /etc/xdg)

# git keeps some of its own files private
find "${DIRS[@]}" -name .git -prune -o \( -type f -not -perm -o=r -o -type d -not -perm -o=rx \) -print > closed.log 2> /dev/null
check closed.log "Not readable for every user"

# KLayout saves the DRC options of gf180mcuD in its macros directory
find "${DIRS[@]}" -path "*/gf180mcuD/libs.tech/klayout/tech/macros" -prune -o \
    \( -type f -o -type d -not -perm -1000 \) -perm -o=w -print > writable.log 2> /dev/null
check writable.log "Writable for every user"

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <access rights> FAILED."
    exit 1
else
    echo "[INFO] Test <access rights> passed."
    exit 0
fi
