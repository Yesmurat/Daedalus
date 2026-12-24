// An adder: PC + 4, and the branch and jal target
module adder #(parameter int XLEN = 64) (

    input  logic [XLEN-1:0] a,
    input  logic [XLEN-1:0] b,
    output logic [XLEN-1:0] y

);

    assign y = a + b;

endmodule // adder
