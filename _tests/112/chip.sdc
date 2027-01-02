# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

create_clock -name clk -period 20 [get_ports clk_PAD]
set_clock_uncertainty 0.25 [get_clocks clk]
set_propagated_clock [get_clocks clk]
set_input_delay 4 -clock clk [get_ports {rst_n_PAD en_PAD load_PAD data_PAD[*]}]
set_output_delay 4 -clock clk [get_ports data_PAD[*]]
set_input_transition 0.5 [all_inputs]
# The load outside the chip in pF
set_load 5 [get_ports data_PAD[*]]
