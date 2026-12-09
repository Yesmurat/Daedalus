/*
SRAM macro probe: one sky130_sram_1rw1r_128x256_8 with both ports driven
from a 128-bit LFSR, its outputs XOR-reduced to two pins, so every macro
pin is routed. Only for checking that the macro gets through ORFS, DRC
and LVS; not part of the core.
*/
module sram_probe (

    input  logic clk,
    input  logic rst,
    output logic out0,
    output logic out1

);

    logic [127:0] lfsr;
    logic [7:0]   addr0, addr1;
    logic [127:0] dout0, dout1;

    // x^128 + x^126 + x^101 + x^99 + 1
    always_ff @(posedge clk)
        if (rst) lfsr <= 128'h1;
        else     lfsr <= {lfsr[126:0], lfsr[127] ^ lfsr[125] ^ lfsr[100] ^ lfsr[98]};

    always_ff @(posedge clk)
        if (rst) begin
            addr0 <= '0;
            addr1 <= 8'h80;
        end

        else begin
            addr0 <= addr0 + 8'd1;
            addr1 <= addr1 + 8'd3;
        end

    sky130_sram_1rw1r_128x256_8 u_sram (

        .clk0   ( clk          ),
        .csb0   ( 1'b0         ),
        .web0   ( lfsr[0]      ),
        .wmask0 ( lfsr[16:1]   ),
        .addr0  ( addr0        ),
        .din0   ( lfsr         ),
        .dout0  ( dout0        ),
        .clk1   ( clk          ),
        .csb1   ( 1'b0         ),
        .addr1  ( addr1        ),
        .dout1  ( dout1        )

    );

    always_ff @(posedge clk) begin
        out0 <= ^dout0;
        out1 <= ^dout1;
    end

endmodule // sram_probe
