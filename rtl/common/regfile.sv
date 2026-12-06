// Register file: 31 registers of flip-flops (x0 isn't stored), two read
// ports read combinationally in ID, one write port written from WB.
//
// Not reset: x1-x31 power up undefined, which RISC-V allows. x0 reads as
// zero.
//
// The write lands at the end of the cycle, so a read in ID of the register
// WB is writing now gets the value being written (write-first bypass). x0
// wins over that: an instruction writing x0 (e.g. `j`/`ret`) is common, and
// a read of x0 (e.g. any `li`) must still see zero.
module regfile (

    input  logic        clk,
    input  logic        we3,
    input  logic [4:0]  a1,
    input  logic [4:0]  a2,
    input  logic [4:0]  a3,
    input  logic [31:0] wd3,
    output logic [31:0] rd1,
    output logic [31:0] rd2

);

    logic [31:0] rf[31:1];

    always_ff @(posedge clk)
        if (we3 && a3 != 5'd0) rf[a3] <= wd3;

    always_comb begin

        // port 1
        if (a1 == 0)                  rd1 = 32'b0; // x0 is hardwired to zero
        else if (we3 && (a3 == a1))   rd1 = wd3;   // being written now
        else                          rd1 = rf[a1];

        // port 2
        if (a2 == 0)                  rd2 = 32'b0;
        else if (we3 && (a3 == a2))   rd2 = wd3;
        else                          rd2 = rf[a2];

    end

endmodule // Register file
