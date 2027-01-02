# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# LibreLane PDK configuration of nangate45 (digital-only). Values without a
# comment follow the nangate45 platform of OpenROAD-flow-scripts.
#
# There is no Magic or Netgen setup. A design configuration therefore has to
# switch off the Magic and LVS steps, see the README.md in the PDK root.

set ::env(PROCESS) 45
set ::env(DEF_UNITS_PER_MICRON) 2000

if { ![info exist ::env(STD_CELL_LIBRARY)] } {
	set ::env(STD_CELL_LIBRARY) "NangateOpenCellLibrary"
}

set ::env(VDD_NET) "VDD"
set ::env(GND_NET) "VSS"
set ::env(VDD_PIN) "VDD"
set ::env(GND_PIN) "VSS"
set ::env(SCL_POWER_PINS) [list "VDD"]
set ::env(SCL_GROUND_PINS) [list "VSS"]

set tech_dir "$::env(PDK_ROOT)/$::env(PDK)/libs.tech"
set scl_dir "$::env(PDK_ROOT)/$::env(PDK)/libs.ref/$::env(STD_CELL_LIBRARY)"

# The via resistances come from the tech LEF.
set ::env(TECH_LEFS) [dict create "nom_*" "$tech_dir/techlef/NangateOpenCellLibrary.tech.lef"]
# Wire RC of the estimates before extraction (kOhm and fF per um), as in setRC.tcl
# of the platform. The capacitances of the tech LEF are about half of the extracted
# ones, which leaves slow nets after routing.
set ::env(LAYERS_RC) [dict create]
foreach {layer res cap} {
	metal1 5.42860E-03 7.41819E-02
	metal2 3.57167E-03 8.33611E-02
	metal3 3.57147E-03 1.03981E-01
	metal4 1.50001E-03 1.19150E-01
	metal5 1.50000E-03 1.09256E-01
	metal6 1.50000E-03 1.14168E-01
	metal7 1.87501E-04 1.17491E-01
	metal8 1.87501E-04 9.45346E-02
	metal9 3.74996E-05 1.06091E-01
	metal10 3.75000E-05 7.37095E-01
} {
	dict set ::env(LAYERS_RC) "*" $layer res $res
	dict set ::env(LAYERS_RC) "*" $layer cap $cap
}
set ::env(SIGNAL_WIRE_RC_LAYERS) [list "metal3"]
set ::env(CLOCK_WIRE_RC_LAYERS) [list "metal5"]
# FreePDK45 has typical wires only.
set ::env(RCX_RULESETS) [dict create "nom_*" "$tech_dir/openrcx/nangate45_typ.rules"]

set ::env(DEFAULT_CORNER) "nom_tt_025C_1v10"
set ::env(TIMING_VIOLATION_CORNERS) "*"
set ::env(STA_CORNERS) [list \
	"nom_tt_025C_1v10" \
	"nom_ss_125C_0v95" \
	"nom_ff_000C_1v25" \
]
# Exactly one entry must match DEFAULT_CORNER.
set ::env(LIB) [dict create \
	"*_tt_025C_1v10" "$scl_dir/lib/NangateOpenCellLibrary_typical.lib.gz" \
	"*_ss_125C_0v95" "$scl_dir/lib/NangateOpenCellLibrary_slow.lib.gz" \
	"*_ff_000C_1v25" "$scl_dir/lib/NangateOpenCellLibrary_fast.lib.gz" \
]

set ::env(CELL_LEFS) [list "$scl_dir/lef/NangateOpenCellLibrary.lef"]
set ::env(CELL_GDS) [list "$scl_dir/gds/NangateOpenCellLibrary.gds"]
set ::env(CELL_VERILOG_MODELS) [list "$scl_dir/verilog/NangateOpenCellLibrary.v"]
set ::env(CELL_CDLS) [list "$scl_dir/cdl/NangateOpenCellLibrary.cdl"]

set ::env(RT_MIN_LAYER) "metal2"
set ::env(RT_CLOCK_MIN_LAYER) "metal4"
set ::env(RT_MAX_LAYER) "metal10"
set ::env(IO_PIN_H_LAYER) "metal5"
set ::env(IO_PIN_V_LAYER) "metal6"
# One value per routing layer (metal1 to metal10)
set ::env(GRT_LAYER_ADJUSTMENTS) [list 0.99 0.5 0.5 0.25 0.25 0.25 0.25 0.25 0.25 0.25]

# There is no Magic technology, so KLayout writes the GDS.
set ::env(PRIMARY_GDSII_STREAMOUT_TOOL) "klayout"
set ::env(KLAYOUT_TECH) "$tech_dir/klayout/tech/nangate45.lyt"
set ::env(KLAYOUT_PROPERTIES) "$tech_dir/klayout/tech/nangate45.lyp"
set ::env(KLAYOUT_DEF_LAYER_MAP) "$tech_dir/klayout/tech/nangate45.map"
set ::env(KLAYOUT_DRC_RUNSET) "$tech_dir/klayout/drc/nangate45.drc"

set ::env(FP_TRACKS_INFO) "$tech_dir/librelane/tracks.info"

# The layers and widths of the platform, with a smaller pitch, so that a small
# block gets stripes too (the platform has 56 um and 30 um).
set ::env(PDN_MULTILAYER) 1
set ::env(PDN_RAIL_LAYER) "metal1"
set ::env(PDN_RAIL_OFFSET) 0
set ::env(PDN_VERTICAL_LAYER) "metal4"
set ::env(PDN_HORIZONTAL_LAYER) "metal7"
set ::env(PDN_VWIDTH) 0.48
set ::env(PDN_VSPACING) 9.52
set ::env(PDN_VPITCH) 20
set ::env(PDN_VOFFSET) 2
set ::env(PDN_HWIDTH) 1.4
set ::env(PDN_HSPACING) 8.6
set ::env(PDN_HPITCH) 20
set ::env(PDN_HOFFSET) 2
set ::env(PDN_CORE_RING) 0
set ::env(PDN_CORE_RING_VWIDTH) 1.4
set ::env(PDN_CORE_RING_HWIDTH) 1.4
set ::env(PDN_CORE_RING_VSPACING) 1.4
set ::env(PDN_CORE_RING_HSPACING) 1.4
set ::env(PDN_CORE_RING_VOFFSET) 2
set ::env(PDN_CORE_RING_HOFFSET) 2
set ::env(MACRO_BLOCKAGES_LAYER) "metal1 metal2 metal3 metal4"
