// 2-to-1 multiplexer
module mux2 #(parameter int XLEN = 64) (

    input  logic [XLEN-1:0] d0,
    input  logic [XLEN-1:0] d1,
    input  logic            s,
    output logic [XLEN-1:0] y

);

    assign y = s ? d1 : d0;

endmodule // mux2
