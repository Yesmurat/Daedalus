// Data memory: synchronous read with per-byte write enables, so it maps
// onto FPGA block RAM. The core reads and writes it from EX (riscv's
// DMemAddrE/DMemWriteE), so rd holds the word at the previous cycle's
// address - ready for the load in MEM.
//
// wd carries the store value in its low-order bits (byte in wd[7:0],
// halfword in wd[15:0]); byteEnable's pattern says both the width and which
// lane(s) it targets, so the value is first replicated across the word and
// each enabled lane then writes its own slice.
//
// Contents come from INIT_FILE when set (fixed at synthesis, e.g. a board
// build); otherwise, in simulation only, from the +DMEM=<path> plusarg
// (falling back to "dmem.hex" in the run directory).
//
// Only the low address bits are decoded (a 16KB-periodic window at the
// default DEPTH). tests/env/link.ld's DMEM origin (0x80002000) lands inside
// that window without wrapping; tests/env/arch_test_link.ld's (0x80008000)
// wraps to word 0, which scripts/elf2hex.py accounts for when placing .data.
module dmem #(

    parameter int DEPTH     = 4096,
    parameter     INIT_FILE = ""

) (

    input  logic        clk,
    input  logic        en,         // 0 = ignore this cycle's access (the core is stalled)
    input  logic        we,
    input  logic [3:0]  byteEnable,
    input  logic [31:0] a,
    input  logic [31:0] wd,
    output logic [31:0] rd

);

    localparam int AWIDTH = $clog2(DEPTH);

    logic [31:0] RAM[DEPTH-1:0];

    initial begin

        if (INIT_FILE != "") $readmemh(INIT_FILE, RAM);
`ifndef SYNTHESIS
        else begin
            string memfile;
            memfile = "dmem.hex";
            void'($value$plusargs("DMEM=%s", memfile));
            $readmemh(memfile, RAM);
        end
`endif

    end

    logic [31:0] wdata;

    always_comb begin

        case (byteEnable)
            4'b0001, 4'b0010, 4'b0100, 4'b1000: wdata = {4{wd[7:0]}};  // sb
            4'b0011, 4'b1100:                   wdata = {2{wd[15:0]}}; // sh
            default:                            wdata = wd;            // sw
        endcase

    end

    always_ff @(posedge clk) begin

        if (en) begin

            for (int i = 0; i < 4; i++)
                if (we && byteEnable[i]) RAM[a[AWIDTH+1:2]][8*i +: 8] <= wdata[8*i +: 8];

            rd <= RAM[a[AWIDTH+1:2]]; // word-aligned

        end

    end

endmodule // Data memory
