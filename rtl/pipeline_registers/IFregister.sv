module IFregister #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        en,
    input  logic        clr,
    input  logic [31:0] d,
    output logic [31:0] q

);

    always_ff @(posedge clk or posedge clr) begin

        if (clr)     q <= RESET_VECTOR;
        else if (en) q <= d;

    end

endmodule // IF stage register
