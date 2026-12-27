# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
# SPDX-License-Identifier: Apache-2.0

set clk_period 4.0
create_clock -name clk -period $clk_period [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks clk]
set_input_delay [expr $clk_period * 0.2] -clock clk [all_inputs -no_clocks]
set_output_delay [expr $clk_period * 0.2] -clock clk [all_outputs]
