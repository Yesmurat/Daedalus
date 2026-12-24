// The cached memory system as the pipeline sees it, for the randomized
// test (cache_main.cpp): the L1 caches (rtl/cache/l1.sv), their AXI4 master
// (rtl/bus/axi4_master.sv) and the latency-model main memory on that link
// (sim/axi_mem.sv), with the protocol checker. Simulation only.
module memsys #(

    parameter int XLEN         = 64,
    parameter int ICACHE_BYTES = 4096,
    parameter int DCACHE_BYTES = 4096,
    parameter int LINE_BYTES   = 16,
    parameter bit WRITE_BACK   = 1'b1,  // data cache policy; else write-through
    parameter int WB_DEPTH     = 4,     //   with this write buffer
    parameter int ICACHE_WAYS  = 4,     // 1, 2 or 4
    parameter int DCACHE_WAYS  = 2,
    parameter int MEM_LATENCY  = 10,
    parameter int MEM_DEPTH    = 32768, // main memory, words: 128 KB
    parameter     MEM_INIT     = ""

) (

    input  logic              clk,
    input  logic              rst,

    input  logic [XLEN-1:0]   IMemAddr,
    output logic [31:0]       RD_instr,
    output logic              IMemStall,

    input  logic              DMemReadE,
    input  logic              DMemWriteE,
    input  logic [XLEN-1:0]   DMemAddrE,
    input  logic [XLEN-1:0]   DMemWDataE,
    input  logic [XLEN/8-1:0] DMemBEE,
    input  logic              DMemFenceIE,
    output logic [XLEN-1:0]   RD_data,
    output logic              DMemStall

);

    logic              m_req_valid, m_req_ready, m_req_write, m_req_line, m_req_inst, m_resp_valid;
    logic [XLEN-1:0]   m_req_addr, m_req_wdata, m_resp_data;
    logic [XLEN/8-1:0] m_req_be;
    logic              ifault, dfault;

    l1 #(

        .XLEN         ( XLEN         ),
        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  )

    ) l1 (

        .clk          ( clk          ),
        .rst          ( rst          ),
        .IMemAddr     ( IMemAddr     ),
        .RD_instr     ( RD_instr     ),
        .IMemStall    ( IMemStall    ),
        .IMemFault    ( ifault       ),
        .DMemReadE    ( DMemReadE    ),
        .DMemWriteE   ( DMemWriteE   ),
        .DMemFenceIE  ( DMemFenceIE  ),
        .DMemHold     ( 1'b0         ),
        .DMemAddrE    ( DMemAddrE    ),
        .DMemWDataE   ( DMemWDataE   ),
        .DMemBEE      ( DMemBEE      ),
        .RD_data      ( RD_data      ),
        .DMemStall    ( DMemStall    ),
        .DMemFault    ( dfault       ),
        .m_req_valid  ( m_req_valid  ),
        .m_req_ready  ( m_req_ready  ),
        .m_req_write  ( m_req_write  ),
        .m_req_line   ( m_req_line   ),
        .m_req_inst   ( m_req_inst   ),
        .m_req_addr   ( m_req_addr   ),
        .m_req_wdata  ( m_req_wdata  ),
        .m_req_be     ( m_req_be     ),
        .m_resp_valid ( m_resp_valid ),
        .m_resp_data  ( m_resp_data  )

    );

    // The caches' bus as AXI4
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
        .rdata      ( m_axi_rdata   ),
        .rresp      ( m_axi_rresp   ),
        .rlast      ( m_axi_rlast   ),
        .rvalid     ( m_axi_rvalid  ),
        .rready     ( m_axi_rready  )

    );

    axi_mem #(.XLEN(XLEN), .DEPTH(MEM_DEPTH), .LATENCY(MEM_LATENCY), .INIT(MEM_INIT)) mm (

        .clk     ( clk           ),
        .rst     ( rst           ),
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

    axi4_check #(.XLEN(XLEN)) check (

        .clk     ( clk           ),
        .rst     ( rst           ),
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

    // Every address the test makes is in memory: nothing is refused
    always_ff @(posedge clk)
        if (!rst) assert (!(ifault && !IMemStall) && !dfault) else $fatal(1, "memsys: an access was refused");

endmodule // memsys
