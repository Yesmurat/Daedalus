/*
The chip: the core (rtl/core/core.sv) with its caches and the SoC's peripherals
(io_axil.sv), main memory off it on AXI4. Pins: clock, reset, the AXI4
bus, the UART and the LEDs. The peripherals' map is soc.sv's. The UART's
bit time is fixed at synthesis, from CLK_HZ.
*/
module chip #(

    parameter int XLEN          = 64,
    parameter bit EARLY_RESTART = 1'b1, // the instruction cache's
    parameter bit PREFETCH      = 1'b0,
    parameter int CLK_HZ        = 107_526_882,
    parameter int BAUD          = 115_200,
    parameter int LED_BITS      = 8,
    parameter int ICACHE_BYTES  = 2048,
    parameter int DCACHE_BYTES  = 2048,
    parameter int ICACHE_WAYS   = 4,
    parameter int DCACHE_WAYS   = 4

) (

    input  logic                clk,
    input  logic                rst_n,   // asynchronous

    output logic                m_axi_awid,
    output logic [XLEN-1:0]     m_axi_awaddr,
    output logic [7:0]          m_axi_awlen,
    output logic [2:0]          m_axi_awsize,
    output logic [1:0]          m_axi_awburst,
    output logic                m_axi_awlock,
    output logic [3:0]          m_axi_awcache,
    output logic [2:0]          m_axi_awprot,
    output logic                m_axi_awvalid,
    input  logic                m_axi_awready,
    output logic [XLEN-1:0]     m_axi_wdata,
    output logic [XLEN/8-1:0]   m_axi_wstrb,
    output logic                m_axi_wlast,
    output logic                m_axi_wvalid,
    input  logic                m_axi_wready,
    input  logic                m_axi_bid,
    input  logic [1:0]          m_axi_bresp,
    input  logic                m_axi_bvalid,
    output logic                m_axi_bready,
    output logic                m_axi_arid,
    output logic [XLEN-1:0]     m_axi_araddr,
    output logic [7:0]          m_axi_arlen,
    output logic [2:0]          m_axi_arsize,
    output logic [1:0]          m_axi_arburst,
    output logic                m_axi_arlock,
    output logic [3:0]          m_axi_arcache,
    output logic [2:0]          m_axi_arprot,
    output logic                m_axi_arvalid,
    input  logic                m_axi_arready,
    input  logic                m_axi_rid,
    input  logic [XLEN-1:0]     m_axi_rdata,
    input  logic [1:0]          m_axi_rresp,
    input  logic                m_axi_rlast,
    input  logic                m_axi_rvalid,
    output logic                m_axi_rready,

    output logic                uart_tx_o,
    output logic [LED_BITS-1:0] leds

);

    // Reset: asserted at once, released on a clock edge
    logic [1:0] rst_sync;
    logic       rst;

    always_ff @(posedge clk or negedge rst_n) begin

        if (!rst_n) rst_sync <= 2'b11;
        else        rst_sync <= {rst_sync[0], 1'b0};

    end

    assign rst = rst_sync[1];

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

    /* verilator lint_off PINCONNECTEMPTY */
    core #(.XLEN(XLEN), .ICACHE_BYTES(ICACHE_BYTES), .DCACHE_BYTES(DCACHE_BYTES), .ICACHE_WAYS(ICACHE_WAYS),
           .DCACHE_WAYS(DCACHE_WAYS), .EARLY_RESTART(EARLY_RESTART), .PREFETCH(PREFETCH)) core (

        .clk        ( clk ),
        .rst        ( rst ),

        // the testbenches' observation ports
        .PCF        (     ),
        .ALUResultM (     ),
        .WriteDataM (     ),
        .MemWriteM  (     ),
        .byteEnable (     ),
        .RegWriteW  (     ),
        .RdW        (     ),
        .ResultW    (     ),
        .PCPlus4W   (     ),
        .*

    );
    /* verilator lint_on PINCONNECTEMPTY */

    io_axil #(.XLEN(XLEN), .CLK_HZ(CLK_HZ), .BAUD(BAUD), .LED_BITS(LED_BITS)) io (

        .clk          ( clk             ),
        .rst          ( rst             ),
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
        .leds         ( leds            ),
        .uart_tx_o    ( uart_tx_o       ),
        .mtime        ( mtime           ),
        .irq_timer    ( irq_timer       ),
        .irq_software ( irq_software    ),
        .irq_external ( irq_external    )

    );

endmodule // chip
