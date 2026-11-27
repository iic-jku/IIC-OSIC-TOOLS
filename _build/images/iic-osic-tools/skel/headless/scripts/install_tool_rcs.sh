#!/bin/bash
# SPDX-FileCopyrightText: 2022-2026 Harald Pretl and Georg Zachl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set -e

echo "[INFO] Installing system-wide tool startup files"
# Tool startup settings live in the tools' system-wide rc files so they
# apply under any HOME (distrobox) and cannot be missed by plain tool runs
cat >> ${TOOLS}/ngspice/share/ngspice/scripts/spinit <<'EOF'

# IIC-OSIC-TOOLS default settings
set ngbehavior=hsa
set ng_nomodcheck
set enable_noisy_r
EOF
cat >> ${TOOLS}/xschem/share/xschem/xschemrc <<'EOF'

# IIC-OSIC-TOOLS: load the PDK xschemrc when PDK_ROOT and PDK point at one
if {[info exists env(PDK_ROOT)] && [info exists env(PDK)] && [file exists $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc]} {
    source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc
}
EOF
cat >> ${TOOLS}/magic/lib/magic/sys/.magicrc <<'EOF'

# IIC-OSIC-TOOLS: load the PDK magicrc when PDK_ROOT and PDK point at one
if {[info exists env(PDK_ROOT)] && [info exists env(PDK)] && [file exists $env(PDK_ROOT)/$env(PDK)/libs.tech/magic/$env(PDK).magicrc]} {
    source $env(PDK_ROOT)/$env(PDK)/libs.tech/magic/$env(PDK).magicrc
}
EOF
