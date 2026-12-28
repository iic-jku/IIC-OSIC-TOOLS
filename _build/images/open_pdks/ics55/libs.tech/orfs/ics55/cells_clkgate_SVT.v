// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// The install script derives the HVT and LVT files by the cell suffix.

module OPENROAD_CLKGATE (CK, E, GCK);
  input CK;
  input E;
  output GCK;

`ifdef OPENROAD_CLKGATE

CKGTX4_9TSVT latch (.CK(CK), .E(E), .TE(1'b0), .Q(GCK));

`else

assign GCK = CK;

`endif

endmodule
