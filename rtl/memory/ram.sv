/*
Main memory for the single-cycle systems (rtl/core/top.sv, soc/soc.sv): one
array, two ports - instructions (read) and data (read, per-byte write) -
both synchronous, addressed a cycle ahead. One address map: a store is
seen by later loads and fetches at its address. Only the low address bits
decode. Loaded from INIT_FILE, or in simulation +MEM=<path>: a hex file of
words from the base, with @ directives (scripts/elf2hex.py). Simulation
model; not synthesized.
*/
module ram #(

    parameter int XLEN      = 64,    // the data port's width
    parameter int DEPTH     = 16384, // 32-bit words
    parameter     INIT_FILE = ""

) (

    input  logic              clk,

    // instructions
    input  logic [XLEN-1:0]   ia,
    output logic [31:0]       ird,

    // data
    input  logic              en,         // 0 = ignore this cycle's access (the core is stalled)
    input  logic              we,
    input  logic [XLEN/8-1:0] byteEnable,
    input  logic [XLEN-1:0]   a,
    input  logic [XLEN-1:0]   wd,         // store data, in its low bits (see the datapath)
    output logic [XLEN-1:0]   rd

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

    logic [XLEN-1:0] wdata;

    store_lanes #(.XLEN(XLEN)) replicate (.wdata(wd), .be(byteEnable), .lanes(wdata));

    // The first 32-bit word of the access's XLEN-bit one
    logic [AWIDTH-1:0] base;
    assign base = a[AWIDTH+1:2] & ~AWIDTH'(XLEN / 32 - 1);

    always_ff @(posedge clk) begin

        ird <= RAM[ia[AWIDTH+1:2]];

        if (en) begin

            for (int i = 0; i < XLEN / 8; i++)
                if (we && byteEnable[i]) RAM[base + AWIDTH'(i / 4)][8*(i % 4) +: 8] <= wdata[8*i +: 8];

            for (int w = 0; w < XLEN / 32; w++)
                rd[32*w +: 32] <= RAM[base + AWIDTH'(w)];

        end

    end

endmodule // ram
