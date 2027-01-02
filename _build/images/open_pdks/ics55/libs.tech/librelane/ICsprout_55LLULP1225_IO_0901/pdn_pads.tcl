# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Power grid of LibreLane for a chip with the pads of this library (PDN_CFG).
# It connects the core ring to the supply pads PVDD1 and PVSS1 over MET3 (east
# and west) and MET2 (north and south). East and west are the better sides: in
# the north and south the MET4 stripes of the other supply cross the way to the
# ring, and the connection fails where a stripe is in line with the pad.

source $::env(SCRIPTS_DIR)/openroad/common/pdn_cfg.tcl

if { $::env(PDN_CORE_RING) == 1 && $::env(PDN_CORE_RING_CONNECT_TO_PADS) == 1 } {
    add_pdn_connect -grid stdcell_grid -layers "MET2 $::env(PDN_HORIZONTAL_LAYER)"
    add_pdn_connect -grid stdcell_grid -layers "MET3 $::env(PDN_VERTICAL_LAYER)"
}
