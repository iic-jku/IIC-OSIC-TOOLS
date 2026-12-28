// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Multiply-accumulate with a gated clock, a latch and a constant output, so
// the flow uses the clock-gate, latch and tie cells of the platform.

module mac (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        en,
    input  wire        hold_n,
    input  wire [15:0] a,
    input  wire [15:0] b,
    output reg  [39:0] acc,
    output reg         en_latched,
    output wire [1:0]  id
);

    wire gclk;
    reg [15:0] a_q, b_q;

    assign id = 2'b10;

    OPENROAD_CLKGATE clkgate (.CK(clk), .E(en), .GCK(gclk));

    always @* if (hold_n) en_latched = en;

    always @(posedge gclk or negedge rst_n) begin
        if (!rst_n) begin
            a_q <= 16'd0;
            b_q <= 16'd0;
            acc <= 40'd0;
        end else begin
            a_q <= a;
            b_q <= b;
            acc <= acc + a_q * b_q;
        end
    end

endmodule
