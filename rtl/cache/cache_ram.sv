/*
A cache array: WORDS words of BITS bits, written in groups of MASK bits.
As OpenROAD's generate_ram builds it (asic/ram/): a write at the clock edge,
to the groups we picks; the read address registered at the edge, the word
read from the array after it - so a read the edge after a write to the same
word gives the new data. With CACHE_RAM_MACROS (the chip's synthesis) it's
the hard macro of its shape; else this model.
*/
module cache_ram #(

    parameter int WORDS = 32,
    parameter int BITS  = 64,
    parameter int MASK  = 64

) (

    input  logic                     clk,

    input  logic [BITS/MASK-1:0]     we,
    input  logic [$clog2(WORDS)-1:0] addr_w,
    input  logic [BITS-1:0]          wdata,

    input  logic [$clog2(WORDS)-1:0] addr_r, // registered: the word is read after the edge
    output logic [BITS-1:0]          rdata

);

    localparam int AW = $clog2(WORDS);

    if (BITS % MASK != 0) begin : g_bad
        $error("cache_ram: BITS must be a multiple of MASK");
    end

`ifdef CACHE_RAM_MACROS

    // the macros built for the chip (asic/ram/Makefile): ram_<words>x<bits>m<mask>;
    // q, as Verilator takes the macro's tristate read bus no further
    logic [BITS-1:0] q;
    assign rdata = q;

    `define CACHE_RAM_MACRO(W_, B_, M_) \
        if (WORDS == W_ && BITS == B_ && MASK == M_) begin : g_``W_``x``B_``m``M_ \
            ram_``W_``x``B_``m``M_ macro (.clk(clk), .D(wdata), .Q(q), .addr_w(addr_w), .addr_r0(addr_r), .we(we)); \
        end \
        else

    `CACHE_RAM_MACRO(32, 64, 64)  // 1 KB: a way of the instruction cache's data,
    `CACHE_RAM_MACRO(16, 24, 24)  // of its tags,
    `CACHE_RAM_MACRO(64, 64, 8)   // of the data cache's data,
    `CACHE_RAM_MACRO(32, 23, 23)  // of its tags (2 KB: of either cache's)
    `CACHE_RAM_MACRO(64, 64, 64)  // 2 KB: a way of the instruction cache's data
    `CACHE_RAM_MACRO(128, 64, 64) // 4 KB
    `CACHE_RAM_MACRO(64, 22, 22)
    `CACHE_RAM_MACRO(256, 64, 8)
    `CACHE_RAM_MACRO(128, 21, 21)
    begin : g_none
        $error("cache_ram: no macro of this shape (asic/ram/Makefile)");
    end

    `undef CACHE_RAM_MACRO

`else

    logic [BITS-1:0] mem [WORDS];
    logic [AW-1:0]   addr_q;

    always_ff @(posedge clk) begin

        for (int g = 0; g < BITS / MASK; g++)
            if (we[g]) mem[addr_w][g*MASK +: MASK] <= wdata[g*MASK +: MASK];

        addr_q <= addr_r;

    end

    assign rdata = mem[addr_q];

`endif

endmodule // cache_ram
