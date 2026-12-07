/*
 * A minimal SoC: the pipeline with single-cycle IMEM and DMEM, and the
 * peripherals (soc_io.sv). CoreMark runs on it, in simulation.
 *
 *   0x8000_0000  IMEM: code, the reset vector; not readable as data
 *   0x8001_0000  DMEM: data and stack; peripheral stores also hit its first 16 bytes
 *   0x4000_0000  LEDS, UART (W: send a byte; R: busy), TIMER (mtime low), CLK_HZ
 *   0x4001_0000  MTIME, MTIMEH, MTIMECMP, MTIMECMPH
 *   0x4002_0000  MSIP, IRQ_EN (external interrupt: the UART is ready)
 */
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

    // Every store writes DMEM, peripheral ones too: gating the write on the
    // address's late top bits would set the clock rate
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
    // Peripherals (soc_io.sv); single-cycle memory, so every access is taken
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
