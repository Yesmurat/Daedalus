// 4-to-1 multiplexer
module mux4 #(parameter int XLEN = 64) (

    input  logic [XLEN-1:0] d0,
    input  logic [XLEN-1:0] d1,
    input  logic [XLEN-1:0] d2,
    input  logic [XLEN-1:0] d3,
    input  logic [1:0]      s,
    output logic [XLEN-1:0] y

);

    always_comb begin

        case (s)

            2'b00: y = d0;
            2'b01: y = d1;
            2'b10: y = d2;
            2'b11: y = d3;

            default: y = '0;

        endcase

    end

endmodule // mux4
