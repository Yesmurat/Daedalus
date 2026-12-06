// The cached memory system, as the core sees it: an instruction cache and
// a data cache (with its write buffer) sharing one bus to the latency-model
// main memory, through the arbiter. Plugs into the core's memory ports
// (rtl/riscv.sv). Simulation only, for the main memory.
module memsys #(

    parameter int ICACHE_BYTES = 4096,
    parameter int DCACHE_BYTES = 4096,
    parameter int LINE_BYTES   = 16,
    parameter bit WRITE_BACK   = 1'b1, // data cache policy; else write-through
    parameter int WB_DEPTH     = 4,    //   with this write buffer
    parameter int ICACHE_WAYS  = 4,    // 1, 2 or 4
    parameter int DCACHE_WAYS  = 2,
    parameter int MEM_LATENCY  = 10,
    parameter int IMEM_DEPTH   = 8192, // main memory, words
    parameter int DMEM_DEPTH   = 4096,
    parameter     IMEM_INIT    = "",
    parameter     DMEM_INIT    = ""

) (

    input  logic        clk,
    input  logic        rst,

    input  logic [31:0] IMemAddr,
    output logic [31:0] RD_instr,
    output logic        IMemStall,

    input  logic        DMemReadE,
    input  logic        DMemWriteE,
    input  logic [31:0] DMemAddrE,
    input  logic [31:0] DMemWDataE,
    input  logic [3:0]  DMemBEE,
    output logic [31:0] RD_data,
    output logic        DMemStall

);

    logic        i_req_valid, i_req_ready, i_resp_valid;
    logic [31:0] i_req_addr;
    logic        d_req_valid, d_req_ready, d_req_write, d_req_line, d_resp_valid;
    logic [31:0] d_req_addr, d_req_wdata;
    logic [3:0]  d_req_be;
    logic        m_req_valid, m_req_ready, m_req_write, m_req_line, m_req_inst, m_resp_valid;
    logic [31:0] m_req_addr, m_req_wdata, m_resp_data;
    logic [3:0]  m_req_be;

    icache #(.BYTES(ICACHE_BYTES), .LINE_BYTES(LINE_BYTES), .WAYS(ICACHE_WAYS)) ic (

        .clk        ( clk          ),
        .rst        ( rst          ),
        .addr       ( IMemAddr     ),
        .rdata      ( RD_instr     ),
        .stall      ( IMemStall    ),
        .req_valid  ( i_req_valid  ),
        .req_ready  ( i_req_ready  ),
        .req_addr   ( i_req_addr   ),
        .resp_valid ( i_resp_valid ),
        .resp_data  ( m_resp_data  )

    );

    dcache #(.BYTES(DCACHE_BYTES), .LINE_BYTES(LINE_BYTES), .WRITE_BACK(WRITE_BACK), .WB_DEPTH(WB_DEPTH),
             .WAYS(DCACHE_WAYS)) dc (

        .clk        ( clk          ),
        .rst        ( rst          ),
        .read       ( DMemReadE    ),
        .write      ( DMemWriteE   ),
        .addr       ( DMemAddrE    ),
        .wdata      ( DMemWDataE   ),
        .be         ( DMemBEE      ),
        .rdata      ( RD_data      ),
        .stall      ( DMemStall    ),
        .req_valid  ( d_req_valid  ),
        .req_ready  ( d_req_ready  ),
        .req_write  ( d_req_write  ),
        .req_line   ( d_req_line   ),
        .req_addr   ( d_req_addr   ),
        .req_wdata  ( d_req_wdata  ),
        .req_be     ( d_req_be     ),
        .resp_valid ( d_resp_valid ),
        .resp_data  ( m_resp_data  )

    );

    mem_arbiter arb (

        .clk          ( clk          ),
        .rst          ( rst          ),
        .i_req_valid  ( i_req_valid  ),
        .i_req_ready  ( i_req_ready  ),
        .i_req_addr   ( i_req_addr   ),
        .i_resp_valid ( i_resp_valid ),
        .d_req_valid  ( d_req_valid  ),
        .d_req_ready  ( d_req_ready  ),
        .d_req_write  ( d_req_write  ),
        .d_req_line   ( d_req_line   ),
        .d_req_addr   ( d_req_addr   ),
        .d_req_wdata  ( d_req_wdata  ),
        .d_req_be     ( d_req_be     ),
        .d_resp_valid ( d_resp_valid ),
        .m_req_valid  ( m_req_valid  ),
        .m_req_ready  ( m_req_ready  ),
        .m_req_write  ( m_req_write  ),
        .m_req_line   ( m_req_line   ),
        .m_req_inst   ( m_req_inst   ),
        .m_req_addr   ( m_req_addr   ),
        .m_req_wdata  ( m_req_wdata  ),
        .m_req_be     ( m_req_be     ),
        .m_resp_valid ( m_resp_valid )

    );

    mainmem #(

        .IDEPTH     ( IMEM_DEPTH     ),
        .DDEPTH     ( DMEM_DEPTH     ),
        .LINE_WORDS ( LINE_BYTES / 4 ),
        .LATENCY    ( MEM_LATENCY    ),
        .IINIT      ( IMEM_INIT      ),
        .DINIT      ( DMEM_INIT      )

    ) mm (

        .clk        ( clk          ),
        .rst        ( rst          ),
        .req_valid  ( m_req_valid  ),
        .req_ready  ( m_req_ready  ),
        .req_write  ( m_req_write  ),
        .req_line   ( m_req_line   ),
        .req_inst   ( m_req_inst   ),
        .req_addr   ( m_req_addr   ),
        .req_wdata  ( m_req_wdata  ),
        .req_be     ( m_req_be     ),
        .resp_valid ( m_resp_valid ),
        .resp_data  ( m_resp_data  )

    );

endmodule // memsys
