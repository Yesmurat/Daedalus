// The PC: IF stage register
module IFregister #(

    parameter int        XLEN         = 64,
    parameter [XLEN-1:0] RESET_VECTOR = XLEN'(32'h80000000)

) (

    input  logic            clk,
    input  logic            en,
    input  logic            clr,
    input  logic [XLEN-1:0] d,
    output logic [XLEN-1:0] q

);

    always_ff @(posedge clk) begin

        if (clr)     q <= RESET_VECTOR;
        else if (en) q <= d;

    end

endmodule // IFregister
