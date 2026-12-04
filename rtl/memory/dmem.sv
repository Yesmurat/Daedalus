// Data memory
// Word-addressed, byte-address input, with per-byte write enables. Backing file
// is selected at run time via the +DMEM=<path> plusarg (falls back to
// "dmem.hex" in the run directory).
//
// Only the low address bits are decoded (a 16KB-periodic window at the
// default DEPTH). tests/env/link.ld's DMEM origin (0x80002000) lands inside
// that window without wrapping; tests/env/arch_test_link.ld's (0x80008000)
// wraps to word 0, which scripts/elf2hex.py accounts for when placing .data.
module dmem #(parameter DEPTH = 4096) (

    input  logic        clk,
    input  logic        we,
    input  logic [3:0]  byteEnable,
    input  logic [31:0] a,
    input  logic [31:0] wd,
    output logic [31:0] rd

);

    localparam AWIDTH = $clog2(DEPTH);

    logic [31:0] RAM[DEPTH-1:0];

    initial begin

        string memfile;
        memfile = "dmem.hex";
        void'($value$plusargs("DMEM=%s", memfile));
        $readmemh(memfile, RAM);

    end

    assign rd = RAM[a[AWIDTH+1:2]]; // word-aligned

    // wd always carries the store value in its low-order bits (byte in
    // wd[7:0], halfword in wd[15:0]); byteEnable's pattern says both the
    // width and which lane(s) it targets, so the write must pull from wd's
    // low bits rather than the lane's own bit position.
    always_ff @(posedge clk) begin

        if (we) begin

            case (byteEnable)

                4'b0001: RAM[a[AWIDTH+1:2]][7:0]   <= wd[7:0];
                4'b0010: RAM[a[AWIDTH+1:2]][15:8]  <= wd[7:0];
                4'b0100: RAM[a[AWIDTH+1:2]][23:16] <= wd[7:0];
                4'b1000: RAM[a[AWIDTH+1:2]][31:24] <= wd[7:0];
                4'b0011: RAM[a[AWIDTH+1:2]][15:0]  <= wd[15:0];
                4'b1100: RAM[a[AWIDTH+1:2]][31:16] <= wd[15:0];
                4'b1111: RAM[a[AWIDTH+1:2]]        <= wd;

                default: ; // no write

            endcase

        end

    end

endmodule // Data memory
