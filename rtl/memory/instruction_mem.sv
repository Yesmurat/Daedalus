// DEPTH=8192 (32KB), because riscv-arch-test's coverage tests
// run much larger (tests/env/ arch_test_link.ld's IMEM budget
// assumes this size - see tests/riscv-arch-test/README.md).
module imem #(parameter DEPTH = 8192) (

    input  logic [31:0] a,
    output logic [31:0] rd

);

    localparam AWIDTH = $clog2(DEPTH);

    logic [31:0] RAM[DEPTH-1:0];

    initial begin

        string memfile;
        memfile = "imem.hex";
        void'($value$plusargs("IMEM=%s", memfile));
        $readmemh(memfile, RAM);

    end

    assign rd = RAM[a[AWIDTH+1:2]]; // word aligned

endmodule // Instruction memory
