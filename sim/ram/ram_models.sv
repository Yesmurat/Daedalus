/*
	The caches' RAM macros (asic/ram) as cache_ram's model, for the chip's
	netlist in simulation (asic/Makefile, RAMS=1): sim/ram checks each
	macro's netlist against that model.
*/

module ram_32x64m64 (
    input  logic            clk,
    input  logic [63:0]     D,
    output logic [63:0]     Q,
    input  logic [4:0]      addr_w,
    input  logic [4:0]      addr_r0,
    input  logic [0:0]      we
);

    cache_ram #(.WORDS(32), .BITS(64), .MASK(64)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_16x56m56 (
    input  logic            clk,
    input  logic [55:0]     D,
    output logic [55:0]     Q,
    input  logic [3:0]      addr_w,
    input  logic [3:0]      addr_r0,
    input  logic [0:0]      we
);

    cache_ram #(.WORDS(16), .BITS(56), .MASK(56)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_64x64m8 (
    input  logic            clk,
    input  logic [63:0]     D,
    output logic [63:0]     Q,
    input  logic [5:0]      addr_w,
    input  logic [5:0]      addr_r0,
    input  logic [7:0]      we
);

    cache_ram #(.WORDS(64), .BITS(64), .MASK(8)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_32x55m55 (
    input  logic            clk,
    input  logic [54:0]     D,
    output logic [54:0]     Q,
    input  logic [4:0]      addr_w,
    input  logic [4:0]      addr_r0,
    input  logic [0:0]      we
);

    cache_ram #(.WORDS(32), .BITS(55), .MASK(55)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_128x64m64 (
    input  logic            clk,
    input  logic [63:0]     D,
    output logic [63:0]     Q,
    input  logic [6:0]      addr_w,
    input  logic [6:0]      addr_r0,
    input  logic [0:0]      we
);

    cache_ram #(.WORDS(128), .BITS(64), .MASK(64)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_64x54m54 (
    input  logic            clk,
    input  logic [53:0]     D,
    output logic [53:0]     Q,
    input  logic [5:0]      addr_w,
    input  logic [5:0]      addr_r0,
    input  logic [0:0]      we
);

    cache_ram #(.WORDS(64), .BITS(54), .MASK(54)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_256x64m8 (
    input  logic            clk,
    input  logic [63:0]     D,
    output logic [63:0]     Q,
    input  logic [7:0]      addr_w,
    input  logic [7:0]      addr_r0,
    input  logic [7:0]      we
);

    cache_ram #(.WORDS(256), .BITS(64), .MASK(8)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule

module ram_128x53m53 (
    input  logic            clk,
    input  logic [52:0]     D,
    output logic [52:0]     Q,
    input  logic [6:0]      addr_w,
    input  logic [6:0]      addr_r0,
    input  logic [0:0]      we
);

    cache_ram #(.WORDS(128), .BITS(53), .MASK(53)) model (
        .clk, .we, .addr_w, .wdata(D), .addr_r(addr_r0), .rdata(Q)
    );

endmodule
