/*
The core: the pipeline (riscv.sv), its L1 caches (cache/l1.sv) on an AXI4
master for main memory (bus/axi4_master.sv), and an AXI4-Lite master for
the peripherals (bus/io_port.sv: 0x4xxx_xxxx, uncached; an error answer is
a load or store access fault). Interrupts and the machine timer come in on
wires (riscv.sv). Memory is below 2^PABITS: the caches refuse a fetch,
load or store above it (an instruction, load or store access fault).
*/
module core #(

    parameter int        XLEN          = 64,
    parameter [XLEN-1:0] RESET_VECTOR  = XLEN'(32'h80000000),
    parameter int        ICACHE_BYTES  = 4096,
    parameter int        DCACHE_BYTES  = 4096,
    parameter int        LINE_BYTES    = 16,
    parameter bit        WRITE_BACK    = 1'b1, // data cache policy; else write-through
    parameter int        WB_DEPTH      = 4,    // with this write buffer
    parameter int        ICACHE_WAYS   = 4,    // 1, 2 or 4
    parameter int        DCACHE_WAYS   = 2,
    parameter bit        EARLY_RESTART = 1'b1, // the instruction cache's
    parameter bit        PREFETCH      = 1'b0,
    parameter int        PABITS        = 32    // physical address bits

) (

    input  logic              clk,
    input  logic              rst,

    // main memory: AXI4
    output logic              m_axi_awid,
    output logic [XLEN-1:0]   m_axi_awaddr,
    output logic [7:0]        m_axi_awlen,
    output logic [2:0]        m_axi_awsize,
    output logic [1:0]        m_axi_awburst,
    output logic              m_axi_awlock,
    output logic [3:0]        m_axi_awcache,
    output logic [2:0]        m_axi_awprot,
    output logic              m_axi_awvalid,
    input  logic              m_axi_awready,
    output logic [XLEN-1:0]   m_axi_wdata,
    output logic [XLEN/8-1:0] m_axi_wstrb,
    output logic              m_axi_wlast,
    output logic              m_axi_wvalid,
    input  logic              m_axi_wready,
    input  logic              m_axi_bid,
    input  logic [1:0]        m_axi_bresp,
    input  logic              m_axi_bvalid,
    output logic              m_axi_bready,
    output logic              m_axi_arid,
    output logic [XLEN-1:0]   m_axi_araddr,
    output logic [7:0]        m_axi_arlen,
    output logic [2:0]        m_axi_arsize,
    output logic [1:0]        m_axi_arburst,
    output logic              m_axi_arlock,
    output logic [3:0]        m_axi_arcache,
    output logic [2:0]        m_axi_arprot,
    output logic              m_axi_arvalid,
    input  logic              m_axi_arready,
    input  logic              m_axi_rid,
    input  logic [XLEN-1:0]   m_axi_rdata,
    input  logic [1:0]        m_axi_rresp,
    input  logic              m_axi_rlast,
    input  logic              m_axi_rvalid,
    output logic              m_axi_rready,

    // the peripherals: AXI4-Lite
    output logic [XLEN-1:0]   io_axil_awaddr,
    output logic [2:0]        io_axil_awprot,
    output logic              io_axil_awvalid,
    input  logic              io_axil_awready,
    output logic [XLEN-1:0]   io_axil_wdata,
    output logic [XLEN/8-1:0] io_axil_wstrb,
    output logic              io_axil_wvalid,
    input  logic              io_axil_wready,
    input  logic [1:0]        io_axil_bresp,
    input  logic              io_axil_bvalid,
    output logic              io_axil_bready,
    output logic [XLEN-1:0]   io_axil_araddr,
    output logic [2:0]        io_axil_arprot,
    output logic              io_axil_arvalid,
    input  logic              io_axil_arready,
    input  logic [XLEN-1:0]   io_axil_rdata,
    input  logic [1:0]        io_axil_rresp,
    input  logic              io_axil_rvalid,
    output logic              io_axil_rready,

    // interrupts and the machine timer, from the peripherals
    input  logic              irq_software,
    input  logic              irq_timer,
    input  logic              irq_external,
    input  logic [63:0]       mtime,

    // observation ports, for testbenches (riscv.sv)
    output logic [XLEN-1:0]   PCF,
    output logic [XLEN-1:0]   ALUResultM,
    output logic [XLEN-1:0]   WriteDataM,
    output logic              MemWriteM,
    output logic [XLEN/8-1:0] byteEnable,
    output logic              RegWriteW,
    output logic [4:0]        RdW,
    output logic [XLEN-1:0]   ResultW,
    output logic [XLEN-1:0]   PCPlus4W

);

    logic [31:0]       RD_instr;
    logic [XLEN-1:0]   IMemAddr, DMemAddrE, DMemWDataE, RD_data, cache_rd, io_rd;
    logic              IMemStall, IMemFault, DMemStall, DMemReadE, DMemWriteE, DMemFenceIE, io_e;
    logic              cache_stall, cache_fault, io_stall, io_sel, io_fault;
    logic [XLEN/8-1:0] DMemBEE;

    riscv #(.XLEN(XLEN), .RESET_VECTOR(RESET_VECTOR)) cpu (

        .clk          ( clk                    ),
        .clr          ( rst                    ),
        .RD_instr     ( RD_instr               ),
        .RD_data      ( RD_data                ),
        .IMemFault    ( IMemFault              ),
        .DMemFault    ( io_fault | cache_fault ),
        .IMemStall    ( IMemStall              ),
        .DMemStall    ( DMemStall              ),
        .irq_software ( irq_software           ),
        .irq_timer    ( irq_timer              ),
        .irq_external ( irq_external           ),
        .mtime        ( mtime                  ),
        .IMemAddr     ( IMemAddr               ),
        .DMemAddrE    ( DMemAddrE              ),
        .DMemReadE    ( DMemReadE              ),
        .DMemFenceIE  ( DMemFenceIE            ),
        .DMemWriteE   ( DMemWriteE             ),
        .DMemWDataE   ( DMemWDataE             ),
        .DMemBEE      ( DMemBEE                ),
        .PCF          ( PCF                    ),
        .ALUResultM   ( ALUResultM             ),
        .WriteDataM   ( WriteDataM             ),
        .MemWriteM    ( MemWriteM              ),
        .byteEnable   ( byteEnable             ),
        .RegWriteW    ( RegWriteW              ),
        .RdW          ( RdW                    ),
        .ResultW      ( ResultW                ),
        .PCPlus4W     ( PCPlus4W               )

    );

    // The access in EX is a peripheral's: the I/O port's, not the cache's
    assign io_e = DMemAddrE[XLEN-1:28] == (XLEN-28)'(4'h4);

    // ----------------------------------------------------------------
    // The caches, and their bus to main memory as AXI4
    logic              m_req_valid, m_req_ready, m_req_write, m_req_line, m_req_inst, m_resp_valid;
    logic [XLEN-1:0]   m_req_addr, m_req_wdata, m_resp_data;
    logic [XLEN/8-1:0] m_req_be;

    l1 #(

        .XLEN         ( XLEN         ),
        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  ),
        .EARLY_RESTART ( EARLY_RESTART ),
        .PREFETCH     ( PREFETCH     ),
        .PABITS       ( PABITS       )

    ) mem (

        .clk          ( clk                ),
        .rst          ( rst                ),
        .IMemAddr     ( IMemAddr           ),
        .RD_instr     ( RD_instr           ),
        .IMemStall    ( IMemStall          ),
        .IMemFault    ( IMemFault          ),
        .DMemReadE    ( DMemReadE  & ~io_e ),
        .DMemWriteE   ( DMemWriteE & ~io_e ),
        .DMemAddrE    ( DMemAddrE          ),
        .DMemWDataE   ( DMemWDataE         ),
        .DMemBEE      ( DMemBEE            ),
        .DMemFenceIE  ( DMemFenceIE        ), // its address isn't one
        .DMemHold     ( io_stall           ),
        .RD_data      ( cache_rd           ),
        .DMemStall    ( cache_stall        ),
        .DMemFault    ( cache_fault        ),
        .m_req_valid  ( m_req_valid        ),
        .m_req_ready  ( m_req_ready        ),
        .m_req_write  ( m_req_write        ),
        .m_req_line   ( m_req_line         ),
        .m_req_inst   ( m_req_inst         ),
        .m_req_addr   ( m_req_addr         ),
        .m_req_wdata  ( m_req_wdata        ),
        .m_req_be     ( m_req_be           ),
        .m_resp_valid ( m_resp_valid       ),
        .m_resp_data  ( m_resp_data        )

    );

    axi4_master #(.XLEN(XLEN), .LINE_WORDS(LINE_BYTES / (XLEN / 8))) axi (

        .clk        ( clk           ),
        .rst        ( rst           ),
        .req_valid  ( m_req_valid   ),
        .req_ready  ( m_req_ready   ),
        .req_write  ( m_req_write   ),
        .req_line   ( m_req_line    ),
        .req_inst   ( m_req_inst    ),
        .req_addr   ( m_req_addr    ),
        .req_wdata  ( m_req_wdata   ),
        .req_be     ( m_req_be      ),
        .resp_valid ( m_resp_valid  ),
        .resp_data  ( m_resp_data   ),
        .awid       ( m_axi_awid    ),
        .awaddr     ( m_axi_awaddr  ),
        .awlen      ( m_axi_awlen   ),
        .awsize     ( m_axi_awsize  ),
        .awburst    ( m_axi_awburst ),
        .awlock     ( m_axi_awlock  ),
        .awcache    ( m_axi_awcache ),
        .awprot     ( m_axi_awprot  ),
        .awvalid    ( m_axi_awvalid ),
        .awready    ( m_axi_awready ),
        .wdata      ( m_axi_wdata   ),
        .wstrb      ( m_axi_wstrb   ),
        .wlast      ( m_axi_wlast   ),
        .wvalid     ( m_axi_wvalid  ),
        .wready     ( m_axi_wready  ),
        .bid        ( m_axi_bid     ),
        .bresp      ( m_axi_bresp   ),
        .bvalid     ( m_axi_bvalid  ),
        .bready     ( m_axi_bready  ),
        .arid       ( m_axi_arid    ),
        .araddr     ( m_axi_araddr  ),
        .arlen      ( m_axi_arlen   ),
        .arsize     ( m_axi_arsize  ),
        .arburst    ( m_axi_arburst ),
        .arlock     ( m_axi_arlock  ),
        .arcache    ( m_axi_arcache ),
        .arprot     ( m_axi_arprot  ),
        .arvalid    ( m_axi_arvalid ),
        .arready    ( m_axi_arready ),
        .rid        ( m_axi_rid     ),
        .rresp      ( m_axi_rresp   ),
        .rdata      ( m_axi_rdata   ),
        .rlast      ( m_axi_rlast   ),
        .rvalid     ( m_axi_rvalid  ),
        .rready     ( m_axi_rready  )

    );

    // ----------------------------------------------------------------
    // The peripherals, through the I/O port, from MEM
    io_port #(.XLEN(XLEN)) io (

        .clk     ( clk               ),
        .rst     ( rst               ),
        .advance ( ~DMemStall        ),
        .read    ( DMemReadE  & io_e ),
        .write   ( DMemWriteE & io_e ),
        .addr    ( DMemAddrE         ),
        .wdata   ( DMemWDataE        ),
        .be      ( DMemBEE           ),
        .sel     ( io_sel            ),
        .stall   ( io_stall          ),
        .rdata   ( io_rd             ),
        .fault   ( io_fault          ),
        .awaddr  ( io_axil_awaddr    ),
        .awprot  ( io_axil_awprot    ),
        .awvalid ( io_axil_awvalid   ),
        .awready ( io_axil_awready   ),
        .wdata_o ( io_axil_wdata     ),
        .wstrb   ( io_axil_wstrb     ),
        .wvalid  ( io_axil_wvalid    ),
        .wready  ( io_axil_wready    ),
        .bresp   ( io_axil_bresp     ),
        .bvalid  ( io_axil_bvalid    ),
        .bready  ( io_axil_bready    ),
        .araddr  ( io_axil_araddr    ),
        .arprot  ( io_axil_arprot    ),
        .arvalid ( io_axil_arvalid   ),
        .arready ( io_axil_arready   ),
        .rdata_i ( io_axil_rdata     ),
        .rresp   ( io_axil_rresp     ),
        .rvalid  ( io_axil_rvalid    ),
        .rready  ( io_axil_rready    )

    );

    assign DMemStall = cache_stall | io_stall;
    assign RD_data   = io_sel ? io_rd : cache_rd;

endmodule // core
