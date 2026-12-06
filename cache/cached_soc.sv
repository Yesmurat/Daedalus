// The SoC (soc/soc.sv) with caches: the same core and peripherals, but its
// memories are the cached memory system (memsys.sv) - instruction and data
// caches over a latency-model main memory. Simulation only; for measuring
// what caches cost and save (bench/, `make coremark-cache`).
//
// The memory map is soc.sv's. Peripheral accesses (0x4000_0000) bypass the
// data cache and go straight to the peripherals, uncached, as before.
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

    logic [31:0] IMemAddr, DMemAddrE, DMemWDataE;
    logic        DMemWriteE, DMemReadE;
    logic [3:0]  DMemBEE;
    logic [31:0] RD_instr, RD_data, cache_rd, io_rd;
    logic        IMemStall, DMemStall, io_e, io_sel_q;

    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    riscv core (

        .clk        ( clk        ),
        .clr        ( rst        ),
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
        /* verilator lint_off PINCONNECTEMPTY */
        .PCF        (            ),
        .ALUResultM (            ),
        .WriteDataM (            ),
        .MemWriteM  (            ),
        .byteEnable (            ),
        .RegWriteW  (            ),
        .RdW        (            ),
        .ResultW    (            ),
        .PCPlus4W   (            )
        /* verilator lint_on PINCONNECTEMPTY */

    );

    assign io_e = DMemAddrE[31:28] == 4'h4; // the access in EX is a peripheral's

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
        .DMEM_DEPTH   ( DMEM_DEPTH   ),
        .IMEM_INIT    ( IMEM_INIT    ),
        .DMEM_INIT    ( DMEM_INIT    )

    ) mem (

        .clk        ( clk                 ),
        .rst        ( rst                 ),
        .IMemAddr   ( IMemAddr            ),
        .RD_instr   ( RD_instr            ),
        .IMemStall  ( IMemStall           ),
        .DMemReadE  ( DMemReadE  & ~io_e  ),
        .DMemWriteE ( DMemWriteE & ~io_e  ),
        .DMemAddrE  ( DMemAddrE           ),
        .DMemWDataE ( DMemWDataE          ),
        .DMemBEE    ( DMemBEE             ),
        .RD_data    ( cache_rd            ),
        .DMemStall  ( DMemStall           )

    );

    soc_io #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .LED_BITS(LED_BITS)) io (

        .clk       ( clk        ),
        .rst       ( rst        ),
        .take      ( ~DMemStall ),
        .write     ( DMemWriteE ),
        .addr      ( DMemAddrE  ),
        .wdata     ( DMemWDataE ),
        .sel_q     ( io_sel_q   ),
        .rd        ( io_rd      ),
        .leds      ( leds       ),
        .uart_tx_o ( uart_tx_o  ),
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );

    assign RD_data = io_sel_q ? io_rd : cache_rd;

endmodule // cached_soc
