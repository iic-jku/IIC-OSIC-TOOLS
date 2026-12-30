// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Yosys latch map for the Nangate Open Cell Library, which has no latch with
// set or reset.

module $_DLATCH_P_ (input E, input D, output Q);
  DLH_X1 _TECHMAP_DLATCH_P (.G(E), .D(D), .Q(Q));
endmodule

module $_DLATCH_N_ (input E, input D, output Q);
  DLL_X1 _TECHMAP_DLATCH_N (.GN(E), .D(D), .Q(Q));
endmodule
