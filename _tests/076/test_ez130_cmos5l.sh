#!/bin/bash
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Test that the EZ130 8T standard-cell library is available in both IHP PDKs,
# each with only the technology LEF of its own metal stack, and that OpenROAD
# reads the technology LEF, the cell LEF and the Liberty files of each.
# install_ez130.sh builds the CMOS5L copy as links into SG13G2.

if [ -z "${RAND}" ]; then
    RAND=$(hexdump -v -e '/1 "%02x"' -n4 < /dev/urandom)
fi

# test output is kept out of the bind-mounted source tree (see run_integration_tests.sh)
RUNS_DIR=${IIC_TEST_RUNDIR:-/tmp/iic-osic-tools-tests}

ERROR=0
WORKDIR=${RUNS_DIR}/${RAND}/076
LOG=$WORKDIR/ez130_cmos5l.log
mkdir -p "$WORKDIR"
: > "$LOG"

fail() {
    echo "[ERROR] $*" >> "$LOG"
    [ "${DEBUG:-0}" = "1" ] && echo "[ERROR] $*"
    ERROR=1
}

for pdk in ihp-sg13g2 ihp-sg13cmos5l; do
    case "$pdk" in
        ihp-sg13g2)     own=sg13g2;     other=sg13cmos5l ;;
        ihp-sg13cmos5l) own=sg13cmos5l; other=sg13g2 ;;
    esac
    lib_dir=$PDK_ROOT/$pdk/libs.ref/ez130_8t
    tech_lef=$lib_dir/lef/ez130_${own}_tech.lef

    [ -d "$lib_dir" ] || { fail "$lib_dir missing"; continue; }
    broken=$(find "$lib_dir" -xtype l)
    [ -z "$broken" ] || fail "broken links in $lib_dir: $broken"
    [ -f "$tech_lef" ] || fail "$tech_lef missing"
    [ -e "$lib_dir/lef/ez130_${other}_tech.lef" ] && fail "$pdk ships the technology LEF of $other"
    for view in lef/ez130_8t.lef gds/ez130_8t.gds cdl/ez130_8t.cdl verilog/ez130_8t.v; do
        [ -f "$lib_dir/$view" ] || fail "$lib_dir/$view missing"
    done
    libs=("$lib_dir"/lib/*.lib.gz)
    [ -f "${libs[0]}" ] || fail "no Liberty files in $lib_dir/lib"

    # CMOS5L has no Metal5 and no TopMetal2, SG13G2 has both.
    if [ "$pdk" = "ihp-sg13cmos5l" ]; then
        grep -q "^LAYER Metal5" "$tech_lef" && fail "$tech_lef defines Metal5"
    else
        grep -q "^LAYER Metal5" "$tech_lef" || fail "$tech_lef lacks Metal5"
    fi

    tcl=$WORKDIR/read_$own.tcl
    {
        echo "read_lef $tech_lef"
        echo "read_lef $lib_dir/lef/ez130_8t.lef"
        for lib in "${libs[@]}"; do echo "read_liberty $lib"; done
        echo "puts \"cells: [llength [get_lib_cells */*]]\""
        echo "exit"
    } > "$tcl"
    out=$WORKDIR/openroad_$own.log
    openroad -no_init -exit "$tcl" > "$out" 2>&1 || fail "OpenROAD failed on $pdk, see $out"
    grep -q "ERROR" "$out" && fail "OpenROAD reported errors on $pdk, see $out"
    grep -q "^cells: [1-9]" "$out" || fail "OpenROAD read no cells for $pdk, see $out"
done

if [ $ERROR -eq 1 ]; then
    echo "[ERROR] Test <EZ130 8T in ihp-sg13g2 and ihp-sg13cmos5l> FAILED."
    exit 1
else
    echo "[INFO] Test <EZ130 8T in ihp-sg13g2 and ihp-sg13cmos5l> passed."
    exit 0
fi
