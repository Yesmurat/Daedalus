/*
The L1 caches on the pipeline's memory ports, and the arbiter giving them
one bus to main memory (see README.md). fence.i goes to the data cache,
which writes its dirty lines back, then has the instruction cache drop its
lines.
*/
module l1 #(

    parameter int XLEN          = 64,
    parameter int ICACHE_BYTES  = 4096,
    parameter int DCACHE_BYTES  = 4096,
    parameter int LINE_BYTES    = 16,
    parameter bit WRITE_BACK    = 1'b1, // data cache policy; else write-through
    parameter int WB_DEPTH      = 4,    // with this write buffer
    parameter int ICACHE_WAYS   = 4,    // 1, 2 or 4
    parameter int DCACHE_WAYS   = 2,
    parameter bit EARLY_RESTART = 1'b1, // the instruction cache's (icache.sv)
    parameter bit PREFETCH      = 1'b0,
    parameter int PABITS        = 32    // physical address bits: above, accesses are refused

) (

    input  logic              clk,
    input  logic              rst,

    input  logic [XLEN-1:0]   IMemAddr,
    output logic [31:0]       RD_instr,
    output logic              IMemStall,
    output logic              IMemFault,

    input  logic              DMemReadE,
    input  logic              DMemWriteE,
    input  logic [XLEN-1:0]   DMemAddrE,
    input  logic [XLEN-1:0]   DMemWDataE,
    input  logic [XLEN/8-1:0] DMemBEE,
    input  logic              DMemFenceIE,
    input  logic              DMemHold,    // the pipeline is stalled elsewhere (the I/O port)
    output logic [XLEN-1:0]   RD_data,
    output logic              DMemStall,
    output logic              DMemFault,

    // the bus to main memory
    output logic              m_req_valid,
    input  logic              m_req_ready,
    output logic              m_req_write,
    output logic              m_req_line,
    output logic              m_req_inst,
    output logic [XLEN-1:0]   m_req_addr,
    output logic [XLEN-1:0]   m_req_wdata,
    output logic [XLEN/8-1:0] m_req_be,
    input  logic              m_resp_valid,
    input  logic [XLEN-1:0]   m_resp_data

);

    logic              i_req_valid, i_req_ready, i_resp_valid, i_req_prefetch;
    logic [XLEN-1:0]   i_req_addr;
    logic              d_req_valid, d_req_ready, d_req_write, d_req_line, d_resp_valid;
    logic [XLEN-1:0]   d_req_addr, d_req_wdata;
    logic [XLEN/8-1:0] d_req_be;
    logic              ic_inval, ic_inval_ack;

    icache #(.XLEN(XLEN), .BYTES(ICACHE_BYTES), .LINE_BYTES(LINE_BYTES), .WAYS(ICACHE_WAYS),
             .EARLY_RESTART(EARLY_RESTART), .PREFETCH(PREFETCH), .PABITS(PABITS)) ic (

        .clk          ( clk            ),
        .rst          ( rst            ),
        .addr         ( IMemAddr       ),
        .rdata        ( RD_instr       ),
        .stall        ( IMemStall      ),
        .fault        ( IMemFault      ),
        .req_valid    ( i_req_valid    ),
        .req_ready    ( i_req_ready    ),
        .req_prefetch ( i_req_prefetch ),
        .req_addr     ( i_req_addr     ),
        .resp_valid   ( i_resp_valid   ),
        .resp_data    ( m_resp_data    ),
        .invalidate   ( ic_inval       ),
        .inv_ack      ( ic_inval_ack   )

    );

    dcache #(.XLEN(XLEN), .BYTES(DCACHE_BYTES), .LINE_BYTES(LINE_BYTES), .WRITE_BACK(WRITE_BACK), .WB_DEPTH(WB_DEPTH),
             .WAYS(DCACHE_WAYS), .PABITS(PABITS)) dc (

        .clk          ( clk          ),
        .rst          ( rst          ),
        .read         ( DMemReadE    ),
        .write        ( DMemWriteE   ),
        .addr         ( DMemAddrE    ),
        .wdata        ( DMemWDataE   ),
        .be           ( DMemBEE      ),
        .flush        ( DMemFenceIE  ),
        .hold         ( DMemHold     ),
        .rdata        ( RD_data      ),
        .stall        ( DMemStall    ),
        .fault        ( DMemFault    ),
        .req_valid    ( d_req_valid  ),
        .req_ready    ( d_req_ready  ),
        .req_write    ( d_req_write  ),
        .req_line     ( d_req_line   ),
        .req_addr     ( d_req_addr   ),
        .req_wdata    ( d_req_wdata  ),
        .req_be       ( d_req_be     ),
        .resp_valid   ( d_resp_valid ),
        .resp_data    ( m_resp_data  ),
        .ic_inval     ( ic_inval     ),
        .ic_inval_ack ( ic_inval_ack )

    );

    mem_arbiter #(.XLEN(XLEN)) arb (

        .clk            ( clk            ),
        .rst            ( rst            ),
        .i_req_valid    ( i_req_valid    ),
        .i_req_ready    ( i_req_ready    ),
        .i_req_addr     ( i_req_addr     ),
        .i_req_prefetch ( i_req_prefetch ),
        .i_resp_valid   ( i_resp_valid   ),
        .d_req_valid    ( d_req_valid    ),
        .d_req_ready    ( d_req_ready    ),
        .d_req_write    ( d_req_write    ),
        .d_req_line     ( d_req_line     ),
        .d_req_addr     ( d_req_addr     ),
        .d_req_wdata    ( d_req_wdata    ),
        .d_req_be       ( d_req_be       ),
        .d_resp_valid   ( d_resp_valid   ),
        .m_req_valid    ( m_req_valid    ),
        .m_req_ready    ( m_req_ready    ),
        .m_req_write    ( m_req_write    ),
        .m_req_line     ( m_req_line     ),
        .m_req_inst     ( m_req_inst     ),
        .m_req_addr     ( m_req_addr     ),
        .m_req_wdata    ( m_req_wdata    ),
        .m_req_be       ( m_req_be       ),
        .m_resp_valid   ( m_resp_valid   )

    );

endmodule // l1
