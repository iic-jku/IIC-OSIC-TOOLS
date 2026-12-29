// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0

// "logic" is a valid name in Verilog, not in SystemVerilog
`include "step.vh"
module inv(input a, output y); assign y = ~a; endmodule
module cnt(input clk, input rst, output reg [3:0] q, output n);
  wire logic = q[0];
  inv u_inv(.a(logic), .y(n));
  always @(posedge clk or posedge rst) if (rst) q <= 0; else q <= q + `STEP;
endmodule
