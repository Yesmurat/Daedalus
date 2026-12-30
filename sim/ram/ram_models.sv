/*
	The caches' RAM macros (asic/ram) as cache_ram's model, for the chip's
	netlist in simulation (asic/Makefile): sim/ram checks each
	macro's netlist against that model.
*/

module ram_32x64m64 (
    input  logic        clk,
    input  logic [63:0] D,
    output logic [63:0] Q,
    input  logic [4:0]  addr_w,
    input  logic [4:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(32), .BITS(64), .MASK(64)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_32x64m64

module ram_16x24m24 (
    input  logic        clk,
    input  logic [23:0] D,
    output logic [23:0] Q,
    input  logic [3:0]  addr_w,
    input  logic [3:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(16), .BITS(24), .MASK(24)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_16x24m24

module ram_64x64m8 (
    input  logic        clk,
    input  logic [63:0] D,
    output logic [63:0] Q,
    input  logic [5:0]  addr_w,
    input  logic [5:0]  addr_r0,
    input  logic [7:0]  we
);

    cache_ram #(.WORDS(64), .BITS(64), .MASK(8)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_64x64m8

module ram_32x23m23 (
    input  logic        clk,
    input  logic [22:0] D,
    output logic [22:0] Q,
    input  logic [4:0]  addr_w,
    input  logic [4:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(32), .BITS(23), .MASK(23)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_32x23m23

module ram_64x64m64 (
    input  logic        clk,
    input  logic [63:0] D,
    output logic [63:0] Q,
    input  logic [5:0]  addr_w,
    input  logic [5:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(64), .BITS(64), .MASK(64)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_64x64m64

module ram_128x64m64 (
    input  logic        clk,
    input  logic [63:0] D,
    output logic [63:0] Q,
    input  logic [6:0]  addr_w,
    input  logic [6:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(128), .BITS(64), .MASK(64)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_128x64m64

module ram_64x22m22 (
    input  logic        clk,
    input  logic [21:0] D,
    output logic [21:0] Q,
    input  logic [5:0]  addr_w,
    input  logic [5:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(64), .BITS(22), .MASK(22)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_64x22m22

module ram_256x64m8 (
    input  logic        clk,
    input  logic [63:0] D,
    output logic [63:0] Q,
    input  logic [7:0]  addr_w,
    input  logic [7:0]  addr_r0,
    input  logic [7:0]  we
);

    cache_ram #(.WORDS(256), .BITS(64), .MASK(8)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_256x64m8

module ram_128x21m21 (
    input  logic        clk,
    input  logic [20:0] D,
    output logic [20:0] Q,
    input  logic [6:0]  addr_w,
    input  logic [6:0]  addr_r0,
    input  logic [0:0]  we
);

    cache_ram #(.WORDS(128), .BITS(21), .MASK(21)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule // ram_128x21m21
