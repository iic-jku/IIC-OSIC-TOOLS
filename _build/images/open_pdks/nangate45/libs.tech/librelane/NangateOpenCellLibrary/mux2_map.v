// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Yosys MUX2 map for the Nangate Open Cell Library (Z = S ? B : A).

module \$_MUX_ (output Y, input A, input B, input S);
  MUX2_X1 _TECHMAP_MUX (.A(A), .B(B), .S(S), .Z(Y));
endmodule
