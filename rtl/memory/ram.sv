/*
Main memory for the single-cycle systems (rtl/top.sv, soc/soc.sv): one
array, two ports - instructions (read) and data (read, per-byte write) -
both synchronous, addressed a cycle ahead. One address map: a store is
seen by later loads and fetches at its address. Only the low address bits
decode. Loaded from INIT_FILE, or in simulation +MEM=<path>: a hex file of
words from the base, with @ directives (scripts/elf2hex.py). Simulation
model; not synthesized.
*/
module ram #(

    parameter int DEPTH     = 16384, // words
    parameter     INIT_FILE = ""

) (

    input  logic        clk,

    // instructions
    input  logic [31:0] ia,
    output logic [31:0] ird,

    // data
    input  logic        en,         // 0 = ignore this cycle's access (the core is stalled)
    input  logic        we,
    input  logic [3:0]  byteEnable,
    input  logic [31:0] a,
    input  logic [31:0] wd,         // store data, in its low bits (see the datapath)
    output logic [31:0] rd

);

    localparam int AWIDTH = $clog2(DEPTH);

    logic [31:0] RAM[DEPTH-1:0];

    initial begin

        if (INIT_FILE != "") $readmemh(INIT_FILE, RAM);
`ifndef SYNTHESIS
        else begin
            string memfile;
            memfile = "mem.hex";
            void'($value$plusargs("MEM=%s", memfile));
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

        ird <= RAM[ia[AWIDTH+1:2]];

        if (en) begin

            for (int i = 0; i < 4; i++)
                if (we && byteEnable[i]) RAM[a[AWIDTH+1:2]][8*i +: 8] <= wdata[8*i +: 8];

            rd <= RAM[a[AWIDTH+1:2]];

        end

    end

endmodule // ram
