// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Maps the $fa cells of Yosys (the carry-save adders of a multiplier) to full
// adders, and to half adders where an input is constant 0. The install script
// derives the HVT and LVT files by the cell suffix.

(* techmap_celltype = "$fa" *)
module _tech_fa (A, B, C, X, Y);
  parameter WIDTH = 1;
  (* force_downto *) input [WIDTH-1:0] A, B, C;
  (* force_downto *) output [WIDTH-1:0] X, Y;

  parameter _TECHMAP_CONSTVAL_A_ = WIDTH'bx;
  parameter _TECHMAP_CONSTVAL_B_ = WIDTH'bx;
  parameter _TECHMAP_CONSTVAL_C_ = WIDTH'bx;

  genvar i;
  generate
    for (i = 0; i < WIDTH; i = i + 1) begin
      if (_TECHMAP_CONSTVAL_C_[i] === 1'b0)
        ADDHX1_9TSVT ha (.A(A[i]), .B(B[i]), .CO(X[i]), .S(Y[i]));
      else if (_TECHMAP_CONSTVAL_B_[i] === 1'b0)
        ADDHX1_9TSVT ha (.A(A[i]), .B(C[i]), .CO(X[i]), .S(Y[i]));
      else if (_TECHMAP_CONSTVAL_A_[i] === 1'b0)
        ADDHX1_9TSVT ha (.A(B[i]), .B(C[i]), .CO(X[i]), .S(Y[i]));
      else
        ADDFX1_9TSVT fa (.A(A[i]), .B(B[i]), .CI(C[i]), .CO(X[i]), .S(Y[i]));
    end
  endgenerate
endmodule
