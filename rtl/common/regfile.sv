// Register file with synchronous reads, so it can be a RAM (an SRAM or
// register-file macro) rather than 1024 flip-flops and two 32:1 read muxes.
// The SKY130 flow (asic/) currently builds it from flip-flops.
//
// A RAM can't be reset, so neither is this: x1-x31 power up undefined,
// which RISC-V allows. x0 reads as zero regardless of what's stored for it.
//
// A synchronous read needs its address a cycle early: ra1/ra2 are the
// source-register fields of the instruction about to enter ID (taken from
// the fetch bus in IF, or from ID itself while it's stalled, so the read is
// simply repeated), and rd1/rd2 come out in ID alongside it - a1/a2 are
// those same addresses as seen from ID.
//
// The array read therefore misses two writes a combinational read in ID
// would have seen, so both are bypassed:
//   - the write happening now, from WB (as before: write-first);
//   - the write made on the same edge the read was captured on, which a
//     read-before-write RAM doesn't return.
// x0 must win over both: an instruction writing x0 (e.g. `j`/`ret`) is
// common, and a read of x0 (e.g. any `li`) must still see zero.
module regfile (

    input  logic        clk,
    input  logic        we3,
    input  logic [4:0]  ra1, // read addresses, a cycle ahead of a1/a2
    input  logic [4:0]  ra2,
    input  logic [4:0]  a1,
    input  logic [4:0]  a2,
    input  logic [4:0]  a3,
    input  logic [31:0] wd3,
    output logic [31:0] rd1,
    output logic [31:0] rd2

);

    logic [31:0] rf[31:0];
    logic [31:0] rf_rd1, rf_rd2;

    // Previous cycle's write, for the second bypass level.
    logic        we_q;
    logic [4:0]  a3_q;
    logic [31:0] wd_q;

    always_ff @(posedge clk) begin

        if (we3) rf[a3] <= wd3;

        rf_rd1 <= rf[ra1];
        rf_rd2 <= rf[ra2];

        we_q <= we3;
        a3_q <= a3;
        wd_q <= wd3;

    end

    always_comb begin

        // port 1
        if (a1 == 0)                    rd1 = 32'b0; // x0 is hardwired to zero
        else if (we3  && (a3   == a1))  rd1 = wd3;   // being written now
        else if (we_q && (a3_q == a1))  rd1 = wd_q;  // written as the read was taken
        else                            rd1 = rf_rd1;

        // port 2
        if (a2 == 0)                    rd2 = 32'b0;
        else if (we3  && (a3   == a2))  rd2 = wd3;
        else if (we_q && (a3_q == a2))  rd2 = wd_q;
        else                            rd2 = rf_rd2;

    end

endmodule // Register file
