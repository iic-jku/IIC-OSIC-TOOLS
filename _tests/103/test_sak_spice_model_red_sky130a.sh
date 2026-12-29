#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that sak-spice-model-red.py writes a usable corner of the sky130A models.
#
# The script lower-cased the paths, took them relative to the current directory
# and left out the .lib line of the section, so ngspice could not load the
# result, while the exit status was 0 (issue #614).

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

DEBUG=${DEBUG:-0}
ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/103
LIB=${PDK_ROOT:-/foss/pdks}/sky130A/libs.tech/ngspice/sky130.lib.spice

mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit 1

fail() {
    echo "[ERROR] $1"
    ERROR=1
}

# One device of each kind, with the bipolar whose model file has upper-case letters
simulate() {
    cat > "$1.spice" << EOF
* sky130A operating point
.lib "$2" $3
XM1 d g 0 0 sky130_fd_pr__nfet_01v8 L=0.15 W=1 nf=1
XM2 d2 g2 v v sky130_fd_pr__pfet_01v8 L=0.15 W=1 nf=1
XR1 d 0 0 sky130_fd_pr__res_high_po_0p35 L=3.5
XQ1 0 0 e sky130_fd_pr__pnp_05v5_W0p68L0p68
Ie 0 e 10u
Vd d 0 1.8
Vg g 0 1.0
Vv v 0 1.8
Vd2 d2 0 0
Vg2 g2 0 0.8
.control
op
print i(vd) i(vd2) v(e)
quit
.endc
.end
EOF
    ngspice -b "$1.spice" > "$1.log" 2>&1
    grep -E '^(i\(vd2?\)|v\(e\)) = ' "$1.log" > "$1.values"
    [ "$(wc -l < "$1.values")" = 3 ]
}

corner() {
    simulate "full_$1" "$LIB" "$1" || fail "ngspice fails with the full models, corner $1."
    sak-spice-model-red.py -o "$1.red" "$LIB" "$1" > "reduce_$1.log" 2>&1 || fail "The reducer fails for corner $1: $(tail -n 1 "reduce_$1.log")"
    simulate "red_$1" "$1.red" "$1" || fail "ngspice fails with the reduced models, corner $1."
    cmp -s "full_$1.values" "red_$1.values" || fail "The reduced models give another operating point, corner $1."
    [ "$DEBUG" = 1 ] && cat "full_$1.values" "red_$1.values"
}
corner tt
corner ss
cmp -s full_tt.values full_ss.values && fail "The corners tt and ss do not differ."

# A small library: nested sections, repeated and conditional definitions
mkdir -p lib/Sub
cat > lib/top.lib << 'EOF'
* comment
.LIB TT
.include "Sub/Models.inc"
.include 'Sub/Models.inc'
.lib Sub/nested.lib typ
.if (k == 1)
.model dcond d is=1
.else
.model dcond d is=1
.endif
.ENDL
.lib ss
.model wrong d
.endl ss
EOF
printf '.model Dup d\n* comment\n\n+ is=1e-15\n.subckt Cell a b\n.model local d\nd1 a b local\n.ends\n' > lib/Sub/Models.inc
printf '.lib typ\n.include Models.inc\n.param k=1\n.endl typ\n.lib other\n.model wrong d\n.endl\n' > lib/Sub/nested.lib
cat > expected.red << 'EOF'
.lib tt
.model Dup d
+ is=1e-15
.subckt Cell a b
.model local d
d1 a b local
.ends
.param k=1
.if (k == 1)
.model dcond d is=1
.else
.model dcond d is=1
.endif
.endl tt
EOF
sak-spice-model-red.py lib/top.lib tt > small.log 2>&1 || fail "The reducer fails for a small library: $(tail -n 1 small.log)"
diff expected.red lib/top.lib.tt.red || fail "The reduced small library differs."

# An error gives status 1 and leaves the output file as it is
reject() {
    echo keep > out.red
    sak-spice-model-red.py -o "${3:-out.red}" "$1" "$2" > reject.log 2>&1
    local rc=$?
    [ $rc = 1 ] || fail "Status $rc instead of 1: $4"
    grep -q '^\[ERROR\]' reject.log || fail "No error message: $4"
    [ "$(cat out.red)" = keep ] || fail "The output file was changed: $4"
}
reject lib/top.lib nocorner "" "unknown corner"
cp lib/Sub/Models.inc saved.inc
reject lib/top.lib tt lib/Sub/Models.inc "the output is one of the model files"
cmp -s saved.inc lib/Sub/Models.inc || fail "A model file was overwritten."
printf '.lib tt\n.include missing.inc\n.endl\n' > missing.lib
reject missing.lib tt "" "missing include file"
printf '.lib tt\n.model d d\n' > open.lib
reject open.lib tt "" "section without .endl"
printf '.lib tt\n.include loop.inc\n.endl\n' > loop.lib
echo '.include loop.inc' > loop.inc
reject loop.lib tt "" "file that includes itself"
sak-spice-model-red.py > usage.log 2>&1
[ $? = 2 ] || fail "No status 2 without parameters."

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <sak-spice-model-red with sky130A> FAILED."
    exit 1
else
    echo "[INFO] Test <sak-spice-model-red with sky130A> passed."
    exit 0
fi
