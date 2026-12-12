/*
Register file: x1-x31 in flip-flops, not reset (RISC-V allows it), read
in ID with a write-first bypass from WB; x0 reads zero, even while written.
*/
module regfile #(parameter int XLEN = 64) (

    input  logic            clk,
    input  logic            we3,
    input  logic [4:0]      a1,
    input  logic [4:0]      a2,
    input  logic [4:0]      a3,
    input  logic [XLEN-1:0] wd3,
    output logic [XLEN-1:0] rd1,
    output logic [XLEN-1:0] rd2

);

    logic [XLEN-1:0] rf[31:1];

    always_ff @(posedge clk)
        if (we3 && a3 != 5'd0) rf[a3] <= wd3;

    always_comb begin

        // port 1
        if (a1 == 0)                  rd1 = '0;    // x0 is hardwired to zero
        else if (we3 && (a3 == a1))   rd1 = wd3;   // being written now
        else                          rd1 = rf[a1];

        // port 2
        if (a2 == 0)                  rd2 = '0;
        else if (we3 && (a3 == a2))   rd2 = wd3;
        else                          rd2 = rf[a2];

    end

endmodule // Register file
