// The SoC with caches: the core with its L1 caches (rtl/core.sv), the same
// peripherals as soc.sv, and a latency-model main memory (sim/mainmem.sv)
// on the caches' bus. Simulation only, for the main memory; it's what
// CoreMark runs on (bench/, `make coremark-cache`).
//
// The memory map is soc.sv's. Peripheral accesses (0x4000_0000) bypass the
// data cache and go straight to the peripherals, uncached (core.sv).
module cached_soc #(

    parameter int CLK_HZ       = 12_000_000,
    parameter int BAUD         = 115_200,
    parameter int LED_BITS     = 7,
    parameter int ICACHE_BYTES = 4096,
    parameter int DCACHE_BYTES = 4096,
    parameter int LINE_BYTES   = 16,
    parameter bit WRITE_BACK   = 1'b1, // data cache policy; else write-through
    parameter int WB_DEPTH     = 4,
    parameter int ICACHE_WAYS  = 4,
    parameter int DCACHE_WAYS  = 2,
    parameter int MEM_LATENCY  = 10,  // +MEMLAT=<cycles> overrides it
    parameter int IMEM_DEPTH   = 8192,
    parameter int DMEM_DEPTH   = 4096,
    parameter     IMEM_INIT    = "",
    parameter     DMEM_INIT    = ""

) (

    input  logic                clk,
    input  logic                rst,
    output logic [LED_BITS-1:0] leds,
    output logic                uart_tx_o

);

    logic        m_req_valid, m_req_ready, m_req_write, m_req_line, m_req_inst, m_resp_valid;
    logic [31:0] m_req_addr, m_req_wdata, m_resp_data;
    logic [3:0]  m_req_be;
    logic        io_take, io_write, io_sel_q;
    logic [31:0] io_addr, io_wdata, io_rd;
    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    core #(

        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  )

    ) core (

        .clk          ( clk          ),
        .rst          ( rst          ),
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
        /* verilator lint_off PINCONNECTEMPTY */
        .PCF          (              ),
        .ALUResultM   (              ),
        .WriteDataM   (              ),
        .MemWriteM    (              ),
        .byteEnable   (              ),
        .RegWriteW    (              ),
        .RdW          (              ),
        .ResultW      (              ),
        .PCPlus4W     (              )
        /* verilator lint_on PINCONNECTEMPTY */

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

    soc_io #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .LED_BITS(LED_BITS)) io (

        .clk          ( clk          ),
        .rst          ( rst          ),
        .take         ( io_take      ),
        .write        ( io_write     ),
        .addr         ( io_addr      ),
        .wdata        ( io_wdata     ),
        .sel_q        ( io_sel_q     ),
        .rd           ( io_rd        ),
        .leds         ( leds         ),
        .uart_tx_o    ( uart_tx_o    ),
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );

endmodule // cached_soc
