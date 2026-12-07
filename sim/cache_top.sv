// Test top with caches: the core with its L1 caches (rtl/core.sv), the
// latency-model main memory on their bus (mainmem.sv), and the SoC's
// peripherals (soc/soc_io.sv) for the timer and interrupts. The same ports
// as rtl/top.sv, so sim_main.cpp runs the test programs on either (`make
// cache-test`). Simulation only.
module cache_top #(

    parameter [31:0] RESET_VECTOR = 32'h80000000,
    parameter int    ICACHE_BYTES = 4096,
    parameter int    DCACHE_BYTES = 4096,
    parameter int    LINE_BYTES   = 16,
    parameter bit    WRITE_BACK   = 1'b1, // data cache policy; else write-through
    parameter int    WB_DEPTH     = 4,
    parameter int    ICACHE_WAYS  = 4,
    parameter int    DCACHE_WAYS  = 2,
    parameter int    MEM_LATENCY  = 10, // +MEMLAT=<cycles> overrides it

    // Main memory: the uncached test top's sizes (rtl/memory/imem.sv,
    // dmem.sv), for the same programs
    parameter int    IMEM_DEPTH   = 8192,
    parameter int    DMEM_DEPTH   = 4096

) (

    input  logic        clk,
    input  logic        clr,
    output logic [31:0] WriteDataM,
    output logic [31:0] ALUResultM,
    output logic        MemWriteM,
    output logic [3:0]  byteEnable,
    output logic [31:0] PCF,

    output logic        RegWriteW,
    output logic [4:0]  RdW,
    output logic [31:0] ResultW,
    output logic [31:0] PCPlus4W

);

    logic        m_req_valid, m_req_ready, m_req_write, m_req_line, m_req_inst, m_resp_valid;
    logic [31:0] m_req_addr, m_req_wdata, m_resp_data;
    logic [3:0]  m_req_be;
    logic        io_take, io_write, io_sel_q;
    logic [31:0] io_addr, io_wdata, io_rd;
    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    core #(

        .RESET_VECTOR ( RESET_VECTOR ),
        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  )

    ) core (

        .clk          ( clk          ),
        .rst          ( clr          ),
        .m_req_valid  ( m_req_valid  ),
        .m_req_ready  ( m_req_ready  ),
        .m_req_write  ( m_req_write  ),
        .m_req_line   ( m_req_line   ),
        .m_req_inst   ( m_req_inst   ),
        .m_req_addr   ( m_req_addr   ),
        .m_req_wdata  ( m_req_wdata  ),
        .m_req_be     ( m_req_be     ),
        .m_resp_valid ( m_resp_valid ),
        .m_resp_data  ( m_resp_data  ),
        .io_take      ( io_take      ),
        .io_write     ( io_write     ),
        .io_addr      ( io_addr      ),
        .io_wdata     ( io_wdata     ),
        .io_sel_q     ( io_sel_q     ),
        .io_rd        ( io_rd        ),
        .irq_software ( irq_software ),
        .irq_timer    ( irq_timer    ),
        .irq_external ( irq_external ),
        .mtime        ( mtime        ),
        .PCF          ( PCF          ),
        .ALUResultM   ( ALUResultM   ),
        .WriteDataM   ( WriteDataM   ),
        .MemWriteM    ( MemWriteM    ),
        .byteEnable   ( byteEnable   ),
        .RegWriteW    ( RegWriteW    ),
        .RdW          ( RdW          ),
        .ResultW      ( ResultW      ),
        .PCPlus4W     ( PCPlus4W     )

    );

    mainmem #(

        .IDEPTH     ( IMEM_DEPTH     ),
        .DDEPTH     ( DMEM_DEPTH     ),
        .LINE_WORDS ( LINE_BYTES / 4 ),
        .LATENCY    ( MEM_LATENCY    )

    ) mm (

        .clk        ( clk          ),
        .rst        ( clr          ),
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

    soc_io io (

        .clk          ( clk          ),
        .rst          ( clr          ),
        .take         ( io_take      ),
        .write        ( io_write     ),
        .addr         ( io_addr      ),
        .wdata        ( io_wdata     ),
        .sel_q        ( io_sel_q     ),
        .rd           ( io_rd        ),
        /* verilator lint_off PINCONNECTEMPTY */
        .leds         (              ),
        .uart_tx_o    (              ),
        /* verilator lint_on PINCONNECTEMPTY */
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );

endmodule // cache_top
