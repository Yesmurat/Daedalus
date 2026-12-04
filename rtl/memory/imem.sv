// Instruction memory: synchronous read, so it maps onto FPGA block RAM.
// The core addresses it a cycle ahead (riscv's IMemAddr), so rd is the
// instruction at the PC the core holds in the cycle after `a` was given.
//
// Contents come from INIT_FILE when set (fixed at synthesis, e.g. a board
// build); otherwise, in simulation only, from the +IMEM=<path> plusarg
// (falling back to "imem.hex" in the run directory).
//
// The default DEPTH=8192 (32KB) is for simulation: riscv-arch-test's
// coverage tests run much larger (tests/env/arch_test_link.ld's IMEM budget
// assumes this size - see tests/riscv-arch-test/README.md). Only the low
// address bits are decoded.
module imem #(

    parameter int DEPTH     = 8192,
    parameter     INIT_FILE = ""

) (

    input  logic        clk,
    input  logic [31:0] a,
    output logic [31:0] rd

);

    localparam int AWIDTH = $clog2(DEPTH);

    logic [31:0] RAM[DEPTH-1:0];

    initial begin

        if (INIT_FILE != "") $readmemh(INIT_FILE, RAM);
`ifndef SYNTHESIS
        else begin
            string memfile;
            memfile = "imem.hex";
            void'($value$plusargs("IMEM=%s", memfile));
            $readmemh(memfile, RAM);
        end
`endif

    end

    always_ff @(posedge clk) rd <= RAM[a[AWIDTH+1:2]]; // word aligned

endmodule // Instruction memory
