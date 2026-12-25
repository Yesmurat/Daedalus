/*
Test top with caches: the core (rtl/core/core.sv) - its L1 caches on an AXI4
master - with main memory on that link (axi/axi_mem.sv), and the SoC's
peripherals as an AXI4-Lite slave (soc/io_axil.sv) for the timer and
interrupts; both links watched by the protocol checkers. The same ports
as rtl/core/top.sv, so sim_main.cpp runs the test programs on either (`make
cache-test`). Simulation only.
*/
module cache_top #(

    parameter int        XLEN         = 64,
    parameter [XLEN-1:0] RESET_VECTOR = XLEN'(32'h80000000),
    parameter int        ICACHE_BYTES = 4096,
    parameter int        DCACHE_BYTES = 4096,
    parameter int        LINE_BYTES   = 16,
    parameter bit        WRITE_BACK   = 1'b1, // data cache policy; else write-through
    parameter int        WB_DEPTH     = 4,
    parameter int        ICACHE_WAYS  = 4,
    parameter int        DCACHE_WAYS  = 2,
    parameter int        MEM_LATENCY  = 10,   // +MEMLAT=<cycles> overrides it

    // Main memory: the uncached test top's size (rtl/core/top.sv), for the same
    // programs
    parameter int MEM_DEPTH = 16384

) (

    input  logic              clk,
    input  logic              clr,
    output logic [XLEN-1:0]   WriteDataM,
    output logic [XLEN-1:0]   ALUResultM,
    output logic              MemWriteM,
    output logic [XLEN/8-1:0] byteEnable,
    output logic [XLEN-1:0]   PCF,

    output logic              RegWriteW,
    output logic [4:0]        RdW,
    output logic [XLEN-1:0]   ResultW,
    output logic [XLEN-1:0]   PCPlus4W

);

    // The core's links: AXI4 to main memory, AXI4-Lite to the peripherals
    logic              m_axi_awid;
    logic [XLEN-1:0]   m_axi_awaddr;
    logic [7:0]        m_axi_awlen;
    logic [2:0]        m_axi_awsize;
    logic [1:0]        m_axi_awburst;
    logic              m_axi_awlock;
    logic [3:0]        m_axi_awcache;
    logic [2:0]        m_axi_awprot;
    logic              m_axi_awvalid;
    logic              m_axi_awready;
    logic [XLEN-1:0]   m_axi_wdata;
    logic [XLEN/8-1:0] m_axi_wstrb;
    logic              m_axi_wlast;
    logic              m_axi_wvalid;
    logic              m_axi_wready;
    logic              m_axi_bid;
    logic [1:0]        m_axi_bresp;
    logic              m_axi_bvalid;
    logic              m_axi_bready;
    logic              m_axi_arid;
    logic [XLEN-1:0]   m_axi_araddr;
    logic [7:0]        m_axi_arlen;
    logic [2:0]        m_axi_arsize;
    logic [1:0]        m_axi_arburst;
    logic              m_axi_arlock;
    logic [3:0]        m_axi_arcache;
    logic [2:0]        m_axi_arprot;
    logic              m_axi_arvalid;
    logic              m_axi_arready;
    logic              m_axi_rid;
    logic [XLEN-1:0]   m_axi_rdata;
    logic [1:0]        m_axi_rresp;
    logic              m_axi_rlast;
    logic              m_axi_rvalid;
    logic              m_axi_rready;
    logic [XLEN-1:0]   io_axil_awaddr;
    logic [2:0]        io_axil_awprot;
    logic              io_axil_awvalid;
    logic              io_axil_awready;
    logic [XLEN-1:0]   io_axil_wdata;
    logic [XLEN/8-1:0] io_axil_wstrb;
    logic              io_axil_wvalid;
    logic              io_axil_wready;
    logic [1:0]        io_axil_bresp;
    logic              io_axil_bvalid;
    logic              io_axil_bready;
    logic [XLEN-1:0]   io_axil_araddr;
    logic [2:0]        io_axil_arprot;
    logic              io_axil_arvalid;
    logic              io_axil_arready;
    logic [XLEN-1:0]   io_axil_rdata;
    logic [1:0]        io_axil_rresp;
    logic              io_axil_rvalid;
    logic              io_axil_rready;
    logic [63:0]       mtime;
    logic              irq_timer, irq_software, irq_external;

    core #(

        .XLEN         ( XLEN         ),
        .RESET_VECTOR ( RESET_VECTOR ),
        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  )

    ) core (

        .clk ( clk ),
        .rst ( clr ),
        .*

    );

    axi_mem #(.XLEN(XLEN), .DEPTH(MEM_DEPTH), .LATENCY(MEM_LATENCY)) mm (

        .clk     ( clk           ),
        .rst     ( clr           ),
        .awid    ( m_axi_awid    ),
        .awaddr  ( m_axi_awaddr  ),
        .awlen   ( m_axi_awlen   ),
        .awsize  ( m_axi_awsize  ),
        .awburst ( m_axi_awburst ),
        .awlock  ( m_axi_awlock  ),
        .awcache ( m_axi_awcache ),
        .awprot  ( m_axi_awprot  ),
        .awvalid ( m_axi_awvalid ),
        .awready ( m_axi_awready ),
        .wdata   ( m_axi_wdata   ),
        .wstrb   ( m_axi_wstrb   ),
        .wlast   ( m_axi_wlast   ),
        .wvalid  ( m_axi_wvalid  ),
        .wready  ( m_axi_wready  ),
        .bid     ( m_axi_bid     ),
        .bresp   ( m_axi_bresp   ),
        .bvalid  ( m_axi_bvalid  ),
        .bready  ( m_axi_bready  ),
        .arid    ( m_axi_arid    ),
        .araddr  ( m_axi_araddr  ),
        .arlen   ( m_axi_arlen   ),
        .arsize  ( m_axi_arsize  ),
        .arburst ( m_axi_arburst ),
        .arlock  ( m_axi_arlock  ),
        .arcache ( m_axi_arcache ),
        .arprot  ( m_axi_arprot  ),
        .arvalid ( m_axi_arvalid ),
        .arready ( m_axi_arready ),
        .rid     ( m_axi_rid     ),
        .rdata   ( m_axi_rdata   ),
        .rresp   ( m_axi_rresp   ),
        .rlast   ( m_axi_rlast   ),
        .rvalid  ( m_axi_rvalid  ),
        .rready  ( m_axi_rready  )

    );

    io_axil #(.XLEN(XLEN)) io (

        .clk          ( clk             ),
        .rst          ( clr             ),
        .awaddr       ( io_axil_awaddr  ),
        .awprot       ( io_axil_awprot  ),
        .awvalid      ( io_axil_awvalid ),
        .awready      ( io_axil_awready ),
        .wdata        ( io_axil_wdata   ),
        .wstrb        ( io_axil_wstrb   ),
        .wvalid       ( io_axil_wvalid  ),
        .wready       ( io_axil_wready  ),
        .bresp        ( io_axil_bresp   ),
        .bvalid       ( io_axil_bvalid  ),
        .bready       ( io_axil_bready  ),
        .araddr       ( io_axil_araddr  ),
        .arprot       ( io_axil_arprot  ),
        .arvalid      ( io_axil_arvalid ),
        .arready      ( io_axil_arready ),
        .rdata        ( io_axil_rdata   ),
        .rresp        ( io_axil_rresp   ),
        .rvalid       ( io_axil_rvalid  ),
        .rready       ( io_axil_rready  ),
        /* verilator lint_off PINCONNECTEMPTY */
        .leds         (              ),
        .uart_tx_o    (              ),
        /* verilator lint_on PINCONNECTEMPTY */
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );

    axi4_check #(.XLEN(XLEN)) mm_check (

        .clk     ( clk           ),
        .rst     ( clr           ),
        .awid    ( m_axi_awid    ),
        .awaddr  ( m_axi_awaddr  ),
        .awlen   ( m_axi_awlen   ),
        .awsize  ( m_axi_awsize  ),
        .awburst ( m_axi_awburst ),
        .awvalid ( m_axi_awvalid ),
        .awready ( m_axi_awready ),
        .wdata   ( m_axi_wdata   ),
        .wstrb   ( m_axi_wstrb   ),
        .wlast   ( m_axi_wlast   ),
        .wvalid  ( m_axi_wvalid  ),
        .wready  ( m_axi_wready  ),
        .bresp   ( m_axi_bresp   ),
        .bvalid  ( m_axi_bvalid  ),
        .bready  ( m_axi_bready  ),
        .arid    ( m_axi_arid    ),
        .araddr  ( m_axi_araddr  ),
        .arlen   ( m_axi_arlen   ),
        .arsize  ( m_axi_arsize  ),
        .arburst ( m_axi_arburst ),
        .arvalid ( m_axi_arvalid ),
        .arready ( m_axi_arready ),
        .rdata   ( m_axi_rdata   ),
        .rresp   ( m_axi_rresp   ),
        .rlast   ( m_axi_rlast   ),
        .rvalid  ( m_axi_rvalid  ),
        .rready  ( m_axi_rready  )

    );

    axil_check #(.XLEN(XLEN)) io_check (

        .clk     ( clk             ),
        .rst     ( clr             ),
        .awaddr  ( io_axil_awaddr  ),
        .awvalid ( io_axil_awvalid ),
        .awready ( io_axil_awready ),
        .wdata   ( io_axil_wdata   ),
        .wstrb   ( io_axil_wstrb   ),
        .wvalid  ( io_axil_wvalid  ),
        .wready  ( io_axil_wready  ),
        .bresp   ( io_axil_bresp   ),
        .bvalid  ( io_axil_bvalid  ),
        .bready  ( io_axil_bready  ),
        .araddr  ( io_axil_araddr  ),
        .arvalid ( io_axil_arvalid ),
        .arready ( io_axil_arready ),
        .rdata   ( io_axil_rdata   ),
        .rresp   ( io_axil_rresp   ),
        .rvalid  ( io_axil_rvalid  ),
        .rready  ( io_axil_rready  )

    );

endmodule // cache_top
