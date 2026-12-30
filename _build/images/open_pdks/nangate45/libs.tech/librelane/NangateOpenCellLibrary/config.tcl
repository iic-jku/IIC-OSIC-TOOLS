# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0
#
# LibreLane configuration of the Nangate Open Cell Library
set scl_tech_dir "$::env(PDK_ROOT)/$::env(PDK)/libs.tech/librelane/$::env(STD_CELL_LIBRARY)"

set ::env(SYNTH_LATCH_MAP) "$scl_tech_dir/latch_map.v"
set ::env(SYNTH_MUX_MAP) "$scl_tech_dir/mux2_map.v"
set ::env(SYNTH_TRISTATE_MAP) "$scl_tech_dir/tribuff_map.v"

set ::env(PLACE_SITE) "FreePDK45_38x28_10R_NP_162NW_34O"

# The cells have no well or substrate ties. The tap cell also ends the rows.
set ::env(WELLTAP_CELL) "TAPCELL_X1"
set ::env(ENDCAP_CELL) "TAPCELL_X1"
set ::env(FP_TAPCELL_DIST) 120

set ::env(SYNTH_DRIVING_CELL) "BUF_X4/Z"
set ::env(OUTPUT_CAP_LOAD) 3.898
set ::env(SYNTH_BUFFER_CELL) "BUF_X1/A/Z"
set ::env(SYNTH_TIEHI_CELL) "LOGIC1_X1/Z"
set ::env(SYNTH_TIELO_CELL) "LOGIC0_X1/Z"

set ::env(DIODE_CELL) "ANTENNA_X1/A"

# The library has no decap cells.
set ::env(DECAP_CELLS) [list]
set ::env(FILL_CELLS) [list "FILLCELL_X1" "FILLCELL_X2" "FILLCELL_X4" "FILLCELL_X8" "FILLCELL_X16" "FILLCELL_X32"]
set ::env(TRISTATE_CELLS) [list "TBUF_X*" "TINV_X1" "TLAT_X1"]

set ::env(GPL_CELL_PADDING) 0
set ::env(DPL_CELL_PADDING) 0
set ::env(CELL_PAD_EXCLUDE) [list "FILLCELL_X*" "TAPCELL_X1" "LOGIC*_X1" "ANTENNA_X1"]

set ::env(SYNTH_EXCLUDED_CELL_FILE) "$scl_tech_dir/synth_exclude.cells"
set ::env(PNR_EXCLUDED_CELL_FILE) "$scl_tech_dir/pnr_exclude.cells"

# The metal1 rails of the cells (1.4 um rows)
set ::env(PDN_RAIL_WIDTH) 0.17

set ::env(CTS_ROOT_BUFFER) "BUF_X8"
set ::env(CTS_CLK_BUFFERS) [list "CLKBUF_X3" "BUF_X4" "BUF_X8"]

# Generic values (as in the ics55, IHP and sky130 configurations), not
# characterised for this process. The clock uncertainty is lower, as a buffer
# has only about 25 ps in the fast corner: with 0.1 ns the hold repair needs more
# buffers than it may insert.
set ::env(MAX_FANOUT_CONSTRAINT) 10
set ::env(CLOCK_UNCERTAINTY_CONSTRAINT) 0.05
set ::env(CLOCK_TRANSITION_CONSTRAINT) 0.1
set ::env(TIME_DERATING_CONSTRAINT) 5
set ::env(IO_DELAY_CONSTRAINT) 20
