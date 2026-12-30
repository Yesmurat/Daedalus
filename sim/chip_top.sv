/*
The chip (soc/chip.sv) with main memory off it, on its AXI4 pins
(axi/axi_mem.sv), and the protocol checker; chip_main.cpp runs programs on it
(`make chip-rtl-test`, and on the routed netlist `make chip-test`). It
sees the chip's pins only. A test program's result word is picked off the
bus: its environment's fence.i writes it back from the data cache.
*/
module chip_top #(

    parameter int XLEN         = 64,
    parameter int CLK_HZ       = 107_526_882,
    parameter int ICACHE_BYTES = 2048,
    parameter int DCACHE_BYTES = 2048,
    parameter int DCACHE_WAYS  = 4,
    parameter int MEM_DEPTH    = 32768 // words: 128 KB

) (

    input  logic        clk,
    input  logic        rst_n,
    output logic        uart_tx_o,
    output logic [7:0]  leds,

    // a write of the result word (SIGNATURE_ADDR) is on the bus
    output logic        result_valid,
    output logic [31:0] result

);

    logic              m_axi_awid, m_axi_awlock, m_axi_awvalid, m_axi_awready;
    logic [XLEN-1:0]   m_axi_awaddr, m_axi_wdata, m_axi_araddr, m_axi_rdata;
    logic [7:0]        m_axi_awlen, m_axi_arlen;
    logic [2:0]        m_axi_awsize, m_axi_awprot, m_axi_arsize, m_axi_arprot;
    logic [1:0]        m_axi_awburst, m_axi_arburst, m_axi_bresp, m_axi_rresp;
    logic [3:0]        m_axi_awcache, m_axi_arcache;
    logic [XLEN/8-1:0] m_axi_wstrb;
    logic              m_axi_wlast, m_axi_wvalid, m_axi_wready;
    logic              m_axi_bid, m_axi_bvalid, m_axi_bready;
    logic              m_axi_arid, m_axi_arlock, m_axi_arvalid, m_axi_arready;
    logic              m_axi_rid, m_axi_rlast, m_axi_rvalid, m_axi_rready;

`ifdef NETLIST
    chip dut ( .* ); // the netlist's parameters are fixed at synthesis
`else
    chip #(.XLEN(XLEN), .CLK_HZ(CLK_HZ), .ICACHE_BYTES(ICACHE_BYTES), .DCACHE_BYTES(DCACHE_BYTES),
          .DCACHE_WAYS(DCACHE_WAYS)) dut ( .* );
`endif

    axi_mem #(.XLEN(XLEN), .DEPTH(MEM_DEPTH)) mm (

        .clk     ( clk           ),
        .rst     ( !rst_n        ),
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

    axi4_check #(.XLEN(XLEN)) mm_check (

        .clk     ( clk           ),
        .rst     ( !rst_n        ),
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

    // The address of each write beat; the result word is on some of its lanes
    localparam logic [31:0] SIGNATURE_ADDR = 32'h80002ffc;
    localparam int          LANE           = int'(SIGNATURE_ADDR % (XLEN / 8));

    logic [31:0] waddr_q, waddr;

    assign waddr = m_axi_awvalid && m_axi_awready ? 32'(m_axi_awaddr) : waddr_q;

    always_ff @(posedge clk) begin

        if (m_axi_wvalid && m_axi_wready) waddr_q <= waddr + 32'(XLEN / 8);
        else                              waddr_q <= waddr;

    end

    assign result_valid = m_axi_wvalid && m_axi_wready && waddr == SIGNATURE_ADDR - 32'(LANE)
                          && m_axi_wstrb[LANE +: 4] == 4'hf;
    assign result       = m_axi_wdata[8*LANE +: 32];

endmodule // chip_top
