# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer, Julian Schwarz and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Sourced by the tests 026, 031, 047 and 048. They run the regression of https://github.com/iic-jku/open-pdks-regression-tests with one PDK each.
# shellcheck shell=bash

# run_pdk_regression <test number> <pdk> <standard cells>: run the regression and exit with its verdict.
# IIC_TEST_PART=<i>of<n> runs only every n-th cell, starting with the i-th. The runner sets it to spread a long test over several jobs (see runtimes.tsv). Without it, the test runs all cells.
run_pdk_regression() {
    local nr=$1 pdk=$2 scl=$3 part=${IIC_TEST_PART:-1of1}
    local repo=open-pdks-regression-tests name="open-pdks regression tests with $2" tmp log cells

    if [[ ! "$part" =~ ^[1-9][0-9]*of[1-9][0-9]*$ ]] || [ "${part%of*}" -gt "${part#*of}" ]; then
        echo "[ERROR] Test <$name> FAILED! IIC_TEST_PART must be <i>of<n> with 1 <= i <= n, not <$part>."
        exit 1
    fi
    [ "$part" = 1of1 ] || name="$name, part $part"

    if [ -z "${RAND}" ]; then
        RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
    fi

    # test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
    tmp=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}/${RAND}/$nr${IIC_TEST_PART:+_$IIC_TEST_PART}
    log=$tmp/drc_lvs_pex.log
    mkdir -p "$tmp"
    cd "$tmp" || exit 1

    # Clone the main branch of the open-pdks regression tests (incl. submodules)
    [ "$DEBUG" = 1 ] && echo "[INFO] Cloning $repo (main branch, incl. submodules) ..."
    if ! git clone --depth 1 --recursive --shallow-submodules --branch main \
            https://github.com/iic-jku/"$repo".git "$repo" > "$log" 2>&1; then
        echo "[ERROR] Test <$name> FAILED! Could not clone the repository. Check the log file $log for details."
        exit 1
    fi
    cd "$repo/$pdk" || exit 1

    # Allow git to operate on this repo even if the dir owner differs from the
    # container user (avoids "detected dubious ownership")
    git config --global --add safe.directory "$tmp/$repo"

    [ "$DEBUG" = 1 ] && echo "[INFO] Switching to the PDK $pdk ..."
    # shellcheck source=/dev/null
    source sak-pdk-script.sh "$pdk" "$scl" > /dev/null

    # The Makefile takes the cells from the same list, every .gds in layout/
    cells=$(find layout -maxdepth 1 -name '*.gds' -exec basename {} .gds \; | LC_ALL=C sort \
        | awk -v i="${part%of*}" -v n="${part#*of}" 'NR % n == i % n' | tr '\n' ' ')
    if [ -z "$cells" ]; then
        echo "[ERROR] Test <$name> FAILED! No layouts found in $PWD/layout."
        exit 1
    fi

    [ "$DEBUG" = 1 ] && echo "[INFO] Running 'make regression' (output is logged to $log) for the cells $cells"
    if make regression LAYOUT_CELLS="$cells" >> "$log" 2>&1; then
        echo "[INFO] Test <$name> passed."
        exit 0
    fi
    # Name the failing cells here: the log file is gone once a CI runner ends.
    grep -E '^\[REGRESSION\] SUMMARY: (UNEXPECTED|FAILED)' "$log" || tail -n 5 "$log"
    echo "[ERROR] Test <$name> FAILED! Check the log file $log for details."
    exit 1
}
