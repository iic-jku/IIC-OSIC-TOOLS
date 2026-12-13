// w is read by the register but never driven: checkrtl rule undriven
module top (input clk, output reg q);
    wire w;
    always @(posedge clk) q <= w;
endmodule
