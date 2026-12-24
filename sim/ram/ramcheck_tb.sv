// A generated RAM's netlist (asic/ram/) against cache_ram's model of it,
// side by side under the same random writes and reads (ramcheck_main.cpp).
module ramcheck_tb #(

    parameter int WORDS = 32,
    parameter int BITS  = 64,
    parameter int MASK  = 64

) (

    input  logic                     clk,
    input  logic [BITS/MASK-1:0]     we,
    input  logic [$clog2(WORDS)-1:0] addr_w,
    input  logic [BITS-1:0]          wdata,
    input  logic [$clog2(WORDS)-1:0] addr_r,
    output logic [BITS-1:0]          q_netlist,
    output logic [BITS-1:0]          q_model

);

    `RAM_MACRO netlist (.clk(clk), .D(wdata), .Q(q_netlist), .addr_w(addr_w), .addr_r0(addr_r), .we(we));

    cache_ram #(.WORDS(WORDS), .BITS(BITS), .MASK(MASK)) model (

        .clk    ( clk     ),
        .we     ( we      ),
        .addr_w ( addr_w  ),
        .wdata  ( wdata   ),
        .addr_r ( addr_r  ),
        .rdata  ( q_model )

    );

endmodule // ramcheck_tb
