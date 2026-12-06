// Test top with caches: the core, an instruction cache, a data cache with
// its write buffer, and the latency-model main memory behind them, sharing
// one memory bus (see cache/README.md). The same ports as rtl/top.sv, so
// sim/sim_main.cpp runs the test programs on either (`make cache-test`).
// Simulation only.
module cache_top #(

    parameter [31:0] RESET_VECTOR = 32'h80000000,
    parameter int    ICACHE_BYTES = 4096,
    parameter int    DCACHE_BYTES = 4096,
    parameter int    LINE_BYTES   = 16,
    parameter bit    WRITE_BACK   = 1'b1, // data cache policy; else write-through
    parameter int    WB_DEPTH     = 4,
    parameter int    MEM_LATENCY  = 10, // +MEMLAT=<cycles> overrides it

    // Main memory: the block-RAM test top's sizes (rtl/memory/imem.sv,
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

    riscv #(.RESET_VECTOR(RESET_VECTOR)) riscv (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .RD_instr   ( RD_instr   ),
        .RD_data    ( RD_data    ),
        .IMemStall  ( IMemStall  ),
        .DMemStall  ( DMemStall  ),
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
        .MEM_LATENCY  ( MEM_LATENCY  ),
        .IMEM_DEPTH   ( IMEM_DEPTH   ),
        .DMEM_DEPTH   ( DMEM_DEPTH   )

    ) mem (

        .clk        ( clk        ),
        .rst        ( clr        ),
        .IMemAddr   ( IMemAddr   ),
        .RD_instr   ( RD_instr   ),
        .IMemStall  ( IMemStall  ),
        .DMemReadE  ( DMemReadE  ),
        .DMemWriteE ( DMemWriteE ),
        .DMemAddrE  ( DMemAddrE  ),
        .DMemWDataE ( DMemWDataE ),
        .DMemBEE    ( DMemBEE    ),
        .RD_data    ( RD_data    ),
        .DMemStall  ( DMemStall  )

    );

endmodule // cache_top
