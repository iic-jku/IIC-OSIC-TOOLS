#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test if romgen builds a ROM for both IHP PDKs (OpenROAD, VACASK, Magic, KLayout DRC and LVS), and if its checker finds a changed binary file in the layout.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/088

mkdir -p "$WORKDIR"

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

build() {
    local dir=$WORKDIR/$1
    mkdir -p "$dir"
    # 64 words of 8 bits
    seq 1 64 | awk '{printf "\\x%02x", ($1 * 37) % 256}' | xargs -0 printf '%b' > "$dir/rom.bin"
    printf 'name: rom\npdk: %s\ncontent: rom.bin\nwords: 64\nbits: 8\n' "$1" > "$dir/rom.yaml"
    romgen build "$dir/rom.yaml" -o "$dir/out" > "$dir/build.log" 2>&1
}

build ihp-sg13g2 &
PID=$!
build ihp-sg13cmos5l || fail "The build for ihp-sg13cmos5l failed."
wait "$PID" || fail "The build for ihp-sg13g2 failed."

for PDK_NAME in ihp-sg13g2 ihp-sg13cmos5l; do
    dir=$WORKDIR/$PDK_NAME
    grep -q "DRC passed" "$dir/build.log" || fail "No passed DRC for $PDK_NAME."
    grep -q "LVS with klayout passed" "$dir/build.log" || fail "No passed LVS for $PDK_NAME."
    romgen-check chip "$dir/rom.yaml" "$dir/out/gds/rom.gds" > "$dir/check.log" 2>&1 || fail "The content check of the $PDK_NAME layout failed."
    printf '\xff' | dd of="$dir/rom.bin" bs=1 seek=10 conv=notrunc 2> /dev/null
    romgen-check chip "$dir/rom.yaml" "$dir/out/gds/rom.gds" > "$dir/check_changed.log" 2>&1
    grep -q "expected" "$dir/check_changed.log" || fail "The content check of the $PDK_NAME layout misses a changed binary file."
done

if [ $ERROR -eq 1 ]; then
    [ -n "${DEBUG}" ] && tail -n 30 "$WORKDIR"/*/*.log
    echo "[ERROR] Test <romgen with the IHP PDKs> FAILED."
    exit 1
else
    echo "[INFO] Test <romgen with the IHP PDKs> passed."
    exit 0
fi
