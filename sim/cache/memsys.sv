// The cached memory system as the pipeline sees it, for the randomized
// test (cache_main.cpp): the L1 caches (rtl/cache/l1.sv) and the
// latency-model main memory (sim/mainmem.sv) behind them. Simulation only.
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

    logic        m_req_valid, m_req_ready, m_req_write, m_req_line, m_req_inst, m_resp_valid;
    logic [31:0] m_req_addr, m_req_wdata, m_resp_data;
    logic [3:0]  m_req_be;

    l1 #(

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
        .DMemReadE    ( DMemReadE    ),
        .DMemWriteE   ( DMemWriteE   ),
        .DMemAddrE    ( DMemAddrE    ),
        .DMemWDataE   ( DMemWDataE   ),
        .DMemBEE      ( DMemBEE      ),
        .RD_data      ( RD_data      ),
        .DMemStall    ( DMemStall    ),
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
