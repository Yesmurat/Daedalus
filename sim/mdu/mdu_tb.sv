// Unit-test top for the M extension's arithmetic (sim/mdu/mdu_main.cpp):
// the multiplier and the divider side by side, with their own inputs.
module mdu_tb (

    input  logic        clk,
    input  logic        rst,

    input  logic [31:0] mul_a,
    input  logic [31:0] mul_b,
    input  logic [1:0]  mul_op,
    output logic [31:0] mul_result,

    input  logic        div_start,
    input  logic [31:0] div_a,
    input  logic [31:0] div_b,
    input  logic [1:0]  div_op,
    output logic        div_busy,
    output logic [31:0] div_result

);

    multiplier mul (

        .clk    ( clk        ),
        .hold   ( 1'b0       ),
        .a      ( mul_a      ),
        .b      ( mul_b      ),
        .op     ( mul_op     ),
        .result ( mul_result )

    );

    divider div (

        .clk    ( clk        ),
        .rst    ( rst        ),
        .hold   ( 1'b0       ),
        .start  ( div_start  ),
        .a      ( div_a      ),
        .b      ( div_b      ),
        .op     ( div_op     ),
        .busy   ( div_busy   ),
        .result ( div_result )

    );

endmodule
