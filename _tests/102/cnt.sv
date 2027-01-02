// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0

`include "step.vh"
package p; typedef struct packed { logic [2:0] hi; logic lo; } cnt_t; endpackage
interface bus_if; logic v; modport src(output v); modport dst(input v); endinterface
module inv(input logic a, bus_if.src b); assign b.v = ~a; endmodule
module cnt import p::*; (input logic clk, rst, output cnt_t q, output logic n);
  bus_if b();
  inv u_inv(.a(q.lo), .b(b));
  assign n = b.v;
  always_ff @(posedge clk or posedge rst) if (rst) q <= '0; else q <= q + `STEP;
endmodule
