# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Same grid as the LibreLane configuration
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}

define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {MET5}
add_pdn_stripe -grid {grid} -layer {MET1} -width {0.3} -pitch {3.6} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {MET4} -width {1.0} -spacing {1.0} -pitch {16.0} -offset {1.0}
add_pdn_stripe -grid {grid} -layer {MET5} -width {1.0} -spacing {1.0} -pitch {16.0} -offset {1.0}
add_pdn_connect -grid {grid} -layers {MET1 MET4}
add_pdn_connect -grid {grid} -layers {MET4 MET5}
