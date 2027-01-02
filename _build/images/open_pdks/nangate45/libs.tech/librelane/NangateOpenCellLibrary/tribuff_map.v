// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Yosys tristate buffer map for the Nangate Open Cell Library (EN = 1 is off).

module \$_TBUF_ (input A, input E, output Y);
  TBUF_X1 _TECHMAP_TBUF (.A(A), .EN(~E), .Z(Y));
endmodule
