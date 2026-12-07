/*
 * Data memory: synchronous read, per-byte writes, accessed from EX. Loaded
 * from INIT_FILE, or +DMEM=<path> in simulation (default dmem.hex). Only the
 * low address bits decode: the arch tests' DMEM wraps to word 0 (elf2hex.py).
 */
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
