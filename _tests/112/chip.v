// SPDX-FileCopyrightText: 2026-2027 Harald Pretl
// Johannes Kepler University, Department for Integrated Circuits
// SPDX-License-Identifier: Apache-2.0
//
// A counter with a pad ring of the ics55 IO library: clock, reset, enable, a
// bidirectional load port and the supplies of the core and of the IO cells.

`default_nettype none

module chip #(parameter N = 8) (
`ifdef USE_POWER_PINS
    inout wire VDD, VSS, IOVDD, IOVSS,
`endif
    inout wire clk_PAD, rst_n_PAD, en_PAD, load_PAD,
    inout wire [N-1:0] data_PAD
);
    wire clk, rst_n, en, load;
    wire [N-1:0] in, count;

`ifdef USE_POWER_PINS
    wire POC;
`define SUPPLY .VDD(VDD), .VSS(VSS), .VDDD(IOVDD), .VSSD(IOVSS), .POC(POC)
`define SUPPLY_ `SUPPLY,
`else
`define SUPPLY
`define SUPPLY_
`endif

    // One PVDDPOC per ring drives the power-on control signal of all cells.
    (* keep *) PVDDPOC iovdd_pad (`SUPPLY);
    (* keep *) PVSS2 iovss_pad (`SUPPLY);
    (* keep *) PVDD1 vdd_pad (`SUPPLY);
    (* keep *) PVSS1 vss_pad (`SUPPLY);

    PDISDU clk_pad (`SUPPLY_ .PAD(clk_PAD), .C(clk), .IE(1'b1), .PU(1'b0), .PD(1'b0), .ST(1'b0));
    PDISDU rst_n_pad (`SUPPLY_ .PAD(rst_n_PAD), .C(rst_n), .IE(1'b1), .PU(1'b0), .PD(1'b0), .ST(1'b0));
    PDISDU en_pad (`SUPPLY_ .PAD(en_PAD), .C(en), .IE(1'b1), .PU(1'b0), .PD(1'b0), .ST(1'b0));
    PDISDU load_pad (`SUPPLY_ .PAD(load_PAD), .C(load), .IE(1'b1), .PU(1'b0), .PD(1'b0), .ST(1'b0));

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : data
            PDBSDU pad (`SUPPLY_ .PAD(data_PAD[i]), .A(count[i]), .OE(~load), .C(in[i]), .IE(load),
                        .PU(1'b0), .PD(1'b0), .S0(1'b0), .S1(1'b0), .S2(1'b0), .ST(1'b0));
        end
    endgenerate

    core #(.N(N)) core (.clk(clk), .rst_n(rst_n), .en(en), .load(load), .in(in), .count(count));
endmodule

module core #(parameter N = 8) (
    input wire clk, rst_n, en, load,
    input wire [N-1:0] in,
    output reg [N-1:0] count
);
    always @(posedge clk or negedge rst_n)
        if (!rst_n) count <= 0;
        else if (load) count <= in;
        else if (en) count <= count + 1'b1;
endmodule

`default_nettype wire
