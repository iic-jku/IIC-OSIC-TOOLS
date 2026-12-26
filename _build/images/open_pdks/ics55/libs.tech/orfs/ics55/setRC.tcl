# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# Wire and via RC of the estimates before extraction (kOhm and pF per um, kOhm
# per cut), typical corner. From the field solutions behind the OpenRCX rules:
# the nom_* values of icsprout55/libs.tech/librelane/rcx/layers_rc.tcl in
# ckdur/icsprout55-openpdk.
set_layer_rc -layer MET1 -resistance 1.24667E-03 -capacitance 1.43059E-04
set_layer_rc -layer MET2 -resistance 9.14000E-04 -capacitance 1.43170E-04
set_layer_rc -layer MET3 -resistance 9.14000E-04 -capacitance 1.42771E-04
set_layer_rc -layer MET4 -resistance 9.14000E-04 -capacitance 1.42687E-04
set_layer_rc -layer MET5 -resistance 9.14000E-04 -capacitance 1.46588E-04
set_layer_rc -layer T4M2 -resistance 5.97500E-05 -capacitance 1.70941E-04

set_layer_rc -via VIA1 -resistance 2.0E-03
set_layer_rc -via VIA2 -resistance 2.0E-03
set_layer_rc -via VIA3 -resistance 2.0E-03
set_layer_rc -via VIA4 -resistance 2.0E-03
set_layer_rc -via T4V2 -resistance 2.5E-04

set_wire_rc -signal -layer MET3
set_wire_rc -clock -layer MET4
