// 3-to-1 multiplexer
module mux3 #(parameter int XLEN = 64) (

    input  logic [XLEN-1:0] d0,
    input  logic [XLEN-1:0] d1,
    input  logic [XLEN-1:0] d2,
    input  logic [1:0]      s,
    output logic [XLEN-1:0] y

);

    assign y = s[1] ? d2 : (s[0] ? d1 : d0);

endmodule // mux3
