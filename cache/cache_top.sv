// Test top with caches: the core, an instruction cache, a data cache with
// its write buffer, and the latency-model main memory behind them, sharing
// one memory bus (see cache/README.md) - plus the SoC's peripherals
// (soc/soc_io.sv, uncached) for the timer and interrupts. The same ports as
// rtl/top.sv, so sim/sim_main.cpp runs the test programs on either (`make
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

    logic [31:0] RD_instr, RD_data;
    logic [31:0] IMemAddr, DMemAddrE, DMemWDataE;
    logic        DMemWriteE, DMemReadE;
    logic [3:0]  DMemBEE;
    logic        IMemStall, DMemStall;
    logic [31:0] cache_rd, io_rd;
    logic        io_e, io_sel_q;
    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    riscv #(.RESET_VECTOR(RESET_VECTOR)) riscv (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .RD_instr   ( RD_instr   ),
        .RD_data    ( RD_data    ),
        .IMemStall  ( IMemStall  ),
        .DMemStall  ( DMemStall  ),
        .irq_software ( irq_software ),
        .irq_timer    ( irq_timer    ),
        .irq_external ( irq_external ),
        .mtime        ( mtime        ),
        .IMemAddr   ( IMemAddr   ),
        .DMemAddrE  ( DMemAddrE  ),
        .DMemReadE  ( DMemReadE  ),
        .DMemWriteE ( DMemWriteE ),
        .DMemWDataE ( DMemWDataE ),
        .DMemBEE    ( DMemBEE    ),
        .PCF        ( PCF        ),
        .ALUResultM ( ALUResultM ),
        .WriteDataM ( WriteDataM ),
        .MemWriteM  ( MemWriteM  ),
        .byteEnable ( byteEnable ),
        .RegWriteW  ( RegWriteW  ),
        .RdW        ( RdW        ),
        .ResultW    ( ResultW    ),
        .PCPlus4W   ( PCPlus4W   )

    );

    memsys #(

        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  ),
        .MEM_LATENCY  ( MEM_LATENCY  ),
        .IMEM_DEPTH   ( IMEM_DEPTH   ),
        .DMEM_DEPTH   ( DMEM_DEPTH   )

    ) mem (

        .clk        ( clk        ),
        .rst        ( clr        ),
        .IMemAddr   ( IMemAddr   ),
        .RD_instr   ( RD_instr   ),
        .IMemStall  ( IMemStall  ),
        .DMemReadE  ( DMemReadE  & ~io_e ),
        .DMemWriteE ( DMemWriteE & ~io_e ),
        .DMemAddrE  ( DMemAddrE  ),
        .DMemWDataE ( DMemWDataE ),
        .DMemBEE    ( DMemBEE    ),
        .RD_data    ( cache_rd   ),
        .DMemStall  ( DMemStall  )

    );

    // The peripherals, uncached (as in cached_soc.sv)
    assign io_e = DMemAddrE[31:28] == 4'h4;

    /* verilator lint_off PINCONNECTEMPTY */
    soc_io io (

        .clk          ( clk          ),
        .rst          ( clr          ),
        .take         ( ~DMemStall   ),
        .write        ( DMemWriteE   ),
        .addr         ( DMemAddrE    ),
        .wdata        ( DMemWDataE   ),
        .sel_q        ( io_sel_q     ),
        .rd           ( io_rd        ),
        .leds         (              ),
        .uart_tx_o    (              ),
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );
    /* verilator lint_on PINCONNECTEMPTY */

    assign RD_data = io_sel_q ? io_rd : cache_rd;

endmodule // cache_top
