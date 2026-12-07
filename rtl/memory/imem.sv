/*
 * Instruction memory: synchronous read, addressed a cycle ahead. Loaded from
 * INIT_FILE, or in simulation +IMEM=<path> (default imem.hex). 32 KB by
 * default, for the arch tests' larger programs; low address bits decode.
 */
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
