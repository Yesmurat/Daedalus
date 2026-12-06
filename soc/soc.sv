// A minimal SoC around the core: instruction and data memory (single-cycle
// synchronous RAM, loaded with the program) and a few memory-mapped
// peripherals. It's what CoreMark runs on (bench/), in simulation.
//
// Memory map (only the address bits needed to tell these apart decode):
//
//   0x8000_0000  IMEM, IMEM_DEPTH words - code; the reset vector. Only
//                fetched: the data bus can't read it, so constant data
//                lives in DMEM (see bench/link.ld).
//   0x8001_0000  DMEM, DMEM_DEPTH words - .rodata/.data/.bss and the stack.
//                Its first 4 words also take every peripheral store (see
//                the dmem below), so software leaves them unused.
//   0x4000_0000  LEDS     R/W  leds output (low LED_BITS bits)
//   0x4000_0004  UART     W: send the low byte (dropped while busy)
//                         R: bit 0 = transmitter busy
//   0x4000_0008  TIMER    R    clock cycles since reset (mtime's low word)
//   0x4000_000C  CLK_HZ   R    the clock frequency, so firmware can time
//                              itself without hard-coding it
//   0x4001_0000  MTIME, MTIMEH        R/W  the machine timer: clock cycles
//   0x4001_0008  MTIMECMP, MTIMECMPH  R/W  timer interrupt when mtime >= this
//   0x4002_0000  MSIP     R/W  bit 0: software interrupt
//   0x4002_0004  IRQ_EN   R/W  bit 0: external interrupt when the UART is
//                              ready to send
//
// (soc_io.sv has the peripherals; their banks are 64 KB apart so DMEM's
// first 4 words are all their stores alias to.)
//
// A load from either returns its data in MEM, the cycle after EX, as the
// core expects (see riscv.sv): DMEM because it reads synchronously, the
// peripherals because their access is registered on the way (see below).
module soc #(

    parameter int CLK_HZ     = 12_000_000,
    parameter int BAUD       = 115_200,
    parameter int IMEM_DEPTH = 1024,
    parameter int DMEM_DEPTH = 1024,
    parameter     IMEM_INIT  = "",  // memory images (hex) to preload; the
    parameter     DMEM_INIT  = "",  // testbench supplies them (imem/dmem.sv)
    parameter int LED_BITS   = 7

) (

    input  logic                clk,
    input  logic                rst,
    output logic [LED_BITS-1:0] leds,
    output logic                uart_tx_o

);

    // ----------------------------------------------------------------
    // Core
    logic [31:0] IMemAddr, DMemAddrE, DMemWDataE;
    logic        DMemWriteE;
    logic [3:0]  DMemBEE;
    logic [31:0] RD_instr, RD_data;

    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    riscv core (

        .clk        ( clk        ),
        .clr        ( rst        ),
        .RD_instr   ( RD_instr   ),
        .RD_data    ( RD_data    ),
        .IMemStall  ( 1'b0       ), // single-cycle RAM: never stalls
        .DMemStall  ( 1'b0       ),
        .irq_software ( irq_software ),
        .irq_timer    ( irq_timer    ),
        .irq_external ( irq_external ),
        .mtime        ( mtime        ),
        .IMemAddr   ( IMemAddr   ),
        .DMemAddrE  ( DMemAddrE  ),
        .DMemWriteE ( DMemWriteE ),
        .DMemWDataE ( DMemWDataE ),
        .DMemBEE    ( DMemBEE    ),

        // Observation-only outputs, for the RTL testbench
        /* verilator lint_off PINCONNECTEMPTY */
        .DMemReadE  (            ),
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

    // ----------------------------------------------------------------
    // Memories
    logic [31:0] dmem_rd;

    imem #(.DEPTH(IMEM_DEPTH), .INIT_FILE(IMEM_INIT)) im (

        .clk ( clk      ),
        .a   ( IMemAddr ),
        .rd  ( RD_instr )

    );

    // Every store writes DMEM, peripheral ones included. The address comes
    // from the ALU and its top bits settle last, so gating the write enable
    // on "is this a peripheral?" would set the clock rate. A peripheral store
    // also lands in DMEM's first words (only the low address bits index it),
    // which bench/link.ld leaves unused for that reason.
    dmem #(.DEPTH(DMEM_DEPTH), .INIT_FILE(DMEM_INIT)) dm (

        .clk        ( clk        ),
        .en         ( 1'b1       ),
        .we         ( DMemWriteE ),
        .byteEnable ( DMemBEE    ),
        .a          ( DMemAddrE  ),
        .wd         ( DMemWDataE ),
        .rd         ( dmem_rd    )

    );

    // ----------------------------------------------------------------
    // Peripherals (soc_io.sv), their accesses registered out of EX like
    // DMEM's. Single-cycle memory: every access is taken.
    logic        io_sel_q;
    logic [31:0] io_rd;

    soc_io #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .LED_BITS(LED_BITS)) io (

        .clk       ( clk        ),
        .rst       ( rst        ),
        .take      ( 1'b1       ),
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

    assign RD_data = io_sel_q ? io_rd : dmem_rd;

endmodule
