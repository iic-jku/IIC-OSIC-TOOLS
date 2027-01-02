#!/bin/bash
# SPDX-FileCopyrightText: 2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Checks that run on the host and need no image, also on every pull request (.github/workflows/repository-checks.yaml):
# - the start scripts print a container command with the image and the design directory (DRY_RUN=1)
# - shellcheck finds no error in the scripts for users, in the test runner and in the tests
# - every test has a three-digit directory, a row in TESTS.md and a work directory of its own number
# - every test and every part of a split test is in exactly one shard, and runtimes.tsv lists no test that is gone

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
REPO=$PWD
ERROR=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# A stand-in for the container engine that knows no image, and a container only with STUB_CONTAINER=running or =stopped, and one for the display, so the result does not depend on the host
mkdir -p "$TMP/bin" "$TMP/designs"
touch "$TMP/xauth"
printf '#!/bin/sh\ncase "$STUB_CONTAINER $1 $2" in "running ps -"*|"stopped ps -aq") echo 1234 ;; esac\n' > "$TMP/bin/docker"
chmod +x "$TMP/bin/docker"

# start_in_tmp <mode> <DESIGNS> [running|stopped]: with a container, the scripts wait for a key on /dev/tty, which setsid takes away
start_in_tmp() {
    (cd "$TMP" && env PATH="$TMP/bin:$PATH" HOME="$TMP" CONTAINER_ENGINE=docker DRY_RUN=1 DESIGNS="$2" STUB_CONTAINER="$3" XSOCK="$TMP" DISP=:0 XAUTH="$TMP/xauth" \
        ${3:+setsid -w} "$REPO/start_$1.sh" 2>&1 < /dev/null)
}

for mode in vnc x shell jupyter; do
    OUT=$(env PATH="$TMP/bin:$PATH" CONTAINER_ENGINE=docker DRY_RUN=1 DESIGNS="$TMP/designs" DOCKER_USER=user DOCKER_IMAGE=image DOCKER_TAG=tag \
        XSOCK="$TMP" DISP=:0 XAUTH="$TMP/xauth" \
        "./start_$mode.sh" 2>&1 < /dev/null) || fail "start_$mode.sh fails with DRY_RUN=1: $OUT"
    if ! grep -E '^\$ docker run ' <<< "$OUT" | grep -F -- "$TMP/designs:/foss/designs" | grep -qF 'user/image:tag'; then
        fail "start_$mode.sh does not print a run command with the image and the design directory: $OUT"
    fi
    # a relative path, which Docker would take as the name of a volume, and a ~ that the shell did not replace (Docker refuses ~user)
    for designs in designs "~/designs" "~" "~user/designs"; do
        case $designs in "~") WANT=$TMP ;; "~user"*) WANT=$designs ;; *) WANT=$TMP/designs ;; esac
        OUT=$(start_in_tmp "$mode" "$designs")
        grep -E '^\$ docker run ' <<< "$OUT" | grep -qF -- " $WANT:/foss/designs" || fail "start_$mode.sh does not mount DESIGNS=$designs: $OUT"
    done
    # a folder that does not exist yet, which Docker would create as root
    OUT=$(start_in_tmp "$mode" new/designs)
    grep -qxF -- "\$ mkdir -p $TMP/new/designs" <<< "$OUT" || fail "start_$mode.sh does not create the folder of DESIGNS=new/designs: $OUT"
    # macOS has no setsid
    if command -v setsid > /dev/null; then
        for state in running stopped; do
            OUT=$(start_in_tmp "$mode" new/designs $state)
            grep -qE "Container (is running|.* exists)" <<< "$OUT" || fail "start_$mode.sh does not find the $state container: $OUT"
            grep -q "mkdir -p .*new/designs" <<< "$OUT" && fail "start_$mode.sh creates a folder although there is a $state container: $OUT"
        done
    fi
done
for designs in designs "~/designs" "~"; do
    WANT=$TMP/designs
    [ "$designs" = "~" ] && WANT=$TMP
    OUT=$(cd "$TMP" && env DRY_RUN=1 DESIGNS="$designs" HOME="$TMP" "$REPO/start_enroot.sh" shell 2>&1 < /dev/null)
    grep -qF -- " $WANT:/foss/designs" <<< "$OUT" || fail "start_enroot.sh does not mount DESIGNS=$designs: $OUT"
done

if command -v shellcheck > /dev/null; then
    shellcheck --severity=error ./*.sh _tests/*.sh _tests/*/test*.sh || fail "shellcheck found errors"
else
    fail "shellcheck is not installed"
fi

for dir in _tests/*/; do
    nr=$(basename "$dir")
    compgen -G "$dir/test*.sh" > /dev/null || continue
    [[ "$nr" =~ ^[0-9]{3}$ ]] || fail "$dir: the directory of a test has three digits"
    [ "$(grep -cE "^\| $nr " _tests/TESTS.md)" -eq 1 ] || fail "$dir: TESTS.md needs one row for the test"
    for used in $(grep -hoE 'RAND\}?/[0-9]+' "$dir"/test*.sh | sed 's|.*/||' | sort -u); do
        [ "$used" = "$nr" ] || fail "$dir: a script uses the work directory $used"
    done
done
for nr in $(sed -nE 's/^\| ([0-9]+) .*/\1/p' _tests/TESTS.md); do
    compgen -G "_tests/$nr/test*.sh" > /dev/null || fail "TESTS.md: test $nr does not exist"
done

for nr in $(awk '!/^#/ { print $1 }' _tests/runtimes.tsv); do
    compgen -G "_tests/$nr/test*.sh" > /dev/null || fail "runtimes.tsv: test $nr does not exist"
done
ALL=$(cd _tests && IIC_TEST_LIST=1 ./run_integration_tests.sh | sort)
[ "$(sed 's/+[0-9]*of[0-9]*$//' <<< "$ALL" | sort -u | wc -l)" -eq "$(find _tests -name 'test*.sh' | wc -l)" ] || fail "the runner does not list every test"
for n in 2 3; do
    SHARDS=$(for i in $(seq $n); do (cd _tests && IIC_TEST_LIST=1 IIC_TEST_SHARD=$i/$n ./run_integration_tests.sh); done | sort)
    [ "$SHARDS" = "$ALL" ] || fail "with $n shards, a test is missing or in more than one shard"
done

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Repository checks FAILED."
    exit 1
fi
echo "[INFO] Repository checks passed."
