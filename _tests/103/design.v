// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0

// Every part of this module was drawn wrong by netlistsvg without our patch

module pad (inout io, input en, output in);
    assign io = en ? 1'b1 : 1'bz;
    assign in = io;
endmodule

module design (
    input clk, input rst_n, input en, input [1:0] sel, input [3:0] a, input [3:0] b,
    inout io, output reg neg, output reg [3:0] q, output reg [3:0] y, output [3:0] rd,
    output [2:0] red, output [3:0] mix
);
    // The falling clock edge, and an active-low reset with enable
    always @(negedge clk) neg <= a[0];
    always @(posedge clk or negedge rst_n)
        if (!rst_n) q <= 4'd0;
        else if (en) q <= a + 4'd3;

    // Undefined values at several multiplexers
    always @* case (sel)
        2'd0: y = a;
        2'd1: y = en ? b : 4'bx;
        default: y = 4'bx;
    endcase

    // Buses that share a part of their bits
    wire not_a = ~a[0];
    assign red = {&{a[0], b[1], b[2]}, &{not_a, b[1], b[2]}, ^b};

    // A bit without driver, followed by driven ones
    wire open;
    assign mix = {a[3], b[0], open, a[1]};

    reg [3:0] mem [0:3];
    always @(posedge clk) if (en) mem[sel] <= b;
    assign rd = mem[a[1:0]];

    wire from_pad;
    pad u_pad (.io(io), .en(from_pad), .in(from_pad));
endmodule
