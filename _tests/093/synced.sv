// SPDX-FileCopyrightText: 2026-2027 Patrick Fath
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// Two clock domains, the crossing goes through a two-flop synchroniser.
module top (
    input  logic clk_a,
    input  logic clk_b,
    input  logic rst_n,
    input  logic d,
    output logic q
);
    logic src;
    logic meta;
    logic sync;

    always_ff @(posedge clk_a or negedge rst_n) begin
        if (!rst_n) src <= 1'b0;
        else        src <= d;
    end

    always_ff @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            meta <= 1'b0;
            sync <= 1'b0;
        end else begin
            meta <= src;
            sync <= meta;
        end
    end

    always_ff @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) q <= 1'b0;
        else        q <= sync;
    end
endmodule
