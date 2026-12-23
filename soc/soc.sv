/*
A minimal SoC: the pipeline with one single-cycle RAM for instructions
and data, and the peripherals (soc_io.sv). The benchmarks run on it, in
simulation.

	0x8000_0000  RAM: code, the reset vector, data, stack (MEM_DEPTH words)
	0x4000_0000  LEDS, UART (W: send a byte; R: busy), TIMER (mtime low), CLK_HZ
	0x4001_0000  MTIME, MTIMEH, MTIMECMP, MTIMECMPH
	0x4002_0000  MSIP, IRQ_EN (external interrupt: the UART is ready)
*/
module soc #(

    parameter int XLEN      = 64,
    parameter int CLK_HZ    = 12_000_000,
    parameter int BAUD      = 115_200,
    parameter int MEM_DEPTH = 32768, // words: 128 KB
    parameter     MEM_INIT  = "",    // a memory image (hex) to preload; else +MEM (ram.sv)
    parameter int LED_BITS  = 7

) (

    input  logic                clk,
    input  logic                rst,
    output logic [LED_BITS-1:0] leds,
    output logic                uart_tx_o

);

    // ----------------------------------------------------------------
    // Core
    logic [XLEN-1:0]   IMemAddr, DMemAddrE, DMemWDataE, RD_data, io_wdata;
    logic              DMemWriteE, DMemReadE;
    logic [XLEN/8-1:0] DMemBEE;
    logic [31:0]       RD_instr;

    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    riscv #(.XLEN(XLEN)) core (

        .clk          ( clk                 ),
        .clr          ( rst                 ),
        .RD_instr     ( RD_instr            ),
        .RD_data      ( RD_data             ),
        .DMemFault    ( io_err_q & access_q ), // a peripheral access outside the map
        .IMemFault    ( 1'b0                ), // one RAM: every fetch is answered
        .IMemStall    ( 1'b0                ), // single-cycle RAM: never stalls
        .DMemStall    ( 1'b0                ),
        .irq_software ( irq_software        ),
        .irq_timer    ( irq_timer           ),
        .irq_external ( irq_external        ),
        .mtime        ( mtime               ),
        .IMemAddr     ( IMemAddr            ),
        .DMemAddrE    ( DMemAddrE           ),
        .DMemWriteE   ( DMemWriteE          ),
        .DMemWDataE   ( DMemWDataE          ),
        .DMemBEE      ( DMemBEE             ),

        // Observation-only outputs, for the RTL testbench
        /* verilator lint_off PINCONNECTEMPTY */
        .DMemReadE    ( DMemReadE ),
        .DMemFenceIE  (           ), // one memory: nothing for fence.i to do
        .PCF          (           ),
        .ALUResultM   (           ),
        .WriteDataM   (           ),
        .MemWriteM    (           ),
        .byteEnable   (           ),
        .RegWriteW    (           ),
        .RdW          (           ),
        .ResultW      (           ),
        .PCPlus4W     (           )
        /* verilator lint_on PINCONNECTEMPTY */

    );

    // ----------------------------------------------------------------
    // Memory: RAM doesn't take a peripheral's store
    logic [XLEN-1:0] ram_rd;
    logic            io_e;

    assign io_e = DMemAddrE[XLEN-1:28] == (XLEN-28)'(4'h4);

    ram #(.XLEN(XLEN), .DEPTH(MEM_DEPTH), .INIT_FILE(MEM_INIT)) mem (

        .clk        ( clk                ),
        .ia         ( IMemAddr           ),
        .ird        ( RD_instr           ),
        .en         ( 1'b1               ),
        .we         ( DMemWriteE & ~io_e ),
        .byteEnable ( DMemBEE            ),
        .a          ( DMemAddrE          ),
        .wd         ( DMemWDataE         ),
        .rd         ( ram_rd             )

    );

    // ----------------------------------------------------------------
    // Peripherals (soc_io.sv); single-cycle memory, so every access is taken
    logic            io_sel_q, io_err_q, access_q;
    logic [XLEN-1:0] io_rd;

    store_lanes #(.XLEN(XLEN)) io_lanes (.wdata(DMemWDataE), .be(DMemBEE), .lanes(io_wdata));

    soc_io #(.XLEN(XLEN), .CLK_HZ(CLK_HZ), .BAUD(BAUD), .LED_BITS(LED_BITS)) io (

        .clk          ( clk          ),
        .rst          ( rst          ),
        .take         ( 1'b1         ),
        .write        ( DMemWriteE   ),
        .addr         ( DMemAddrE    ),
        .wdata        ( io_wdata     ),
        .be           ( DMemBEE      ),
        .sel_q        ( io_sel_q     ),
        .err_q        ( io_err_q     ),
        .rd           ( io_rd        ),
        .leds         ( leds         ),
        .uart_tx_o    ( uart_tx_o    ),
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );

    assign RD_data = io_sel_q ? io_rd : ram_rd;

    // The instruction in MEM is a load or store (soc_io registers every address)
    always_ff @(posedge clk)
        if (rst) access_q <= 1'b0;
        else     access_q <= DMemReadE | DMemWriteE;

endmodule // soc
