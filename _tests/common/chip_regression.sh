# SPDX-FileCopyrightText: 2026-2027 Simon Dorrer and Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Sourced by the tests 020, 028 and 032. They run the regression of a chip repository, from the macros to the checks of the finished chip.
# shellcheck shell=bash

# run_chip_regression <test number> <name> <repository> <dir of the Makefile> <pdk> [<standard cells>]: run the regression and exit with its verdict.
# The runner sets IIC_TEST_PART to run the macros (1of2) and the chip (2of2) as separate jobs (see runtimes.tsv). The chip part takes the committed macros of the repository. Without IIC_TEST_PART, one job runs both, and the chip takes the macros just built.
run_chip_regression() {
    local nr=$1 name=$2 repo=$3 dir=$4 pdk=$5 scl=$6 tmp log wrap="xvfb-run -a"
    local -a goals

    case "${IIC_TEST_PART:-}" in
        "") goals=(regression) ;;
        1of2) goals=(regression-macros) ;;
        # Two checks of the finished chip at a time, LVS needs too much memory for more
        2of2) goals=(regression-chip REGRESSION_JOBS=2) ;;
        *)
            echo "[ERROR] Test <$name> FAILED! IIC_TEST_PART must be 1of2 or 2of2, not <$IIC_TEST_PART>."
            exit 1
            ;;
    esac
    [ -z "${IIC_TEST_PART:-}" ] || name="$name, part $IIC_TEST_PART"

    if [ -z "${RAND}" ]; then
        RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
    fi

    # test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
    tmp=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}/${RAND}/$nr${IIC_TEST_PART:+_$IIC_TEST_PART}
    log=$tmp/regression.log
    mkdir -p "$tmp"
    cd "$tmp" || exit 1

    # Clone the next_release branch (incl. submodules)
    [ "$DEBUG" = 1 ] && echo "[INFO] Cloning $repo (next_release branch, incl. submodules) ..."
    if ! git clone --depth 1 --recursive --shallow-submodules --branch next_release \
            https://github.com/iic-jku/"$repo".git "$repo" > "$log" 2>&1; then
        echo "[ERROR] Test <$name> FAILED! Could not clone the repository. Check the log file $log for details."
        exit 1
    fi
    cd "$repo/$dir" || exit 1

    # Allow git to operate on this repo even if the dir owner differs from the
    # container user (avoids "detected dubious ownership")
    git config --global --add safe.directory "$tmp/$repo"

    [ "$DEBUG" = 1 ] && echo "[INFO] Switching to the PDK $pdk ..."
    # shellcheck source=/dev/null disable=SC2086
    source sak-pdk-script.sh "$pdk" $scl > /dev/null

    # Chipify runs after the macros it simulates
    [ "${goals[0]}" = regression-macros ] && grep -q '^regression-chipify:' Makefile && goals+=(regression-chipify)

    # With DEBUG=1, run interactively so the ngspice/xschem plots are shown.
    # Otherwise, run headless under a throwaway virtual X server (xvfb-run) so no plot windows pop up.
    [ "$DEBUG" = 1 ] && wrap=""
    [ "$DEBUG" = 1 ] && echo "[INFO] Running 'make ${goals[*]}' (output is logged to $log) ..."
    # shellcheck disable=SC2086
    if $wrap make "${goals[@]}" >> "$log" 2>&1; then
        echo "[INFO] Test <$name> passed."
        exit 0
    fi
    echo "[ERROR] Test <$name> FAILED! Check the log file $log for details."
    exit 1
}
