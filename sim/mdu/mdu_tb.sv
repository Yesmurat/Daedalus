/*
Unit-test top for the M extension's arithmetic (sim/mdu/mdu_main.cpp):
the multiplier and the divider side by side, with their own inputs.
*/
module mdu_tb #(parameter int XLEN = 64) (

    input  logic            clk,
    input  logic            rst,
    input  logic            hold,       // freeze both, as a data stall does

    input  logic            mul_start,
    input  logic [XLEN-1:0] mul_a,
    input  logic [XLEN-1:0] mul_b,
    input  logic [1:0]      mul_op,
    input  logic            mul_word,
    output logic            mul_busy,
    output logic [XLEN-1:0] mul_result,

    input  logic            div_start,
    input  logic [XLEN-1:0] div_a,
    input  logic [XLEN-1:0] div_b,
    input  logic [1:0]      div_op,
    input  logic            div_word,
    output logic            div_busy,
    output logic [XLEN-1:0] div_result

);

    multiplier #(.XLEN(XLEN)) mul (

        .clk    ( clk        ),
        .hold   ( hold       ),
        .start  ( mul_start  ),
        .a      ( mul_a      ),
        .b      ( mul_b      ),
        .op     ( mul_op     ),
        .word   ( mul_word   ),
        .busy   ( mul_busy   ),
        .result ( mul_result )

    );

    divider #(.XLEN(XLEN)) div (

        .clk    ( clk        ),
        .rst    ( rst        ),
        .hold   ( hold       ),
        .start  ( div_start  ),
        .a      ( div_a      ),
        .b      ( div_b      ),
        .op     ( div_op     ),
        .word   ( div_word   ),
        .busy   ( div_busy   ),
        .result ( div_result )

    );

endmodule // mdu_tb
