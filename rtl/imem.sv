// Instruction memory
// Word-addressed, byte-address input. Backing file is selected at run time via
// the +IMEM=<path> plusarg (falls back to "imem.hex" in the run directory),
// so the same compiled simulation binary can be reused across every test program.
module imem #(parameter DEPTH = 2048) (
            input logic [31:0] a,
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
