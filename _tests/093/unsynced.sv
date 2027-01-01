// SPDX-FileCopyrightText: 2026-2027 Patrick Fath
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Two clock domains, the crossing feeds logic in the other domain directly.
module top (
    input  logic clk_a,
    input  logic clk_b,
    input  logic rst_n,
    input  logic d,
    input  logic en,
    output logic q
);
    logic src;

    always_ff @(posedge clk_a or negedge rst_n) begin
        if (!rst_n) src <= 1'b0;
        else        src <= d;
    end

    always_ff @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) q <= 1'b0;
        else        q <= src & en;
    end
endmodule
