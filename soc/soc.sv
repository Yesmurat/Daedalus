// A minimal SoC around the core: instruction and data memory (block RAM,
// preloaded at configuration) and a few memory-mapped peripherals.
//
// Memory map (only the address bits needed to tell these apart decode):
//
//   0x8000_0000  IMEM, IMEM_DEPTH words - code; the reset vector. Only
//                fetched: the data bus can't read it, so constant data
//                lives in DMEM (see soc/sw/link.ld).
//   0x8001_0000  DMEM, DMEM_DEPTH words - .rodata/.data/.bss and the stack
//   0x4000_0000  LEDS     R/W  leds output (low LED_BITS bits)
//   0x4000_0004  UART     W: send the low byte (dropped while busy)
//                         R: bit 0 = transmitter busy
//   0x4000_0008  TIMER    R    clock cycles since reset
//   0x4000_000C  CLK_HZ   R    the clock frequency, so firmware can time
//                              itself without hard-coding it
//
// Peripheral registers read synchronously, like the RAM, so a load from
// either returns its data in MEM as the core expects (see riscv.sv).
module soc #(

    parameter int CLK_HZ     = 12_000_000,
    parameter int BAUD       = 115_200,
    parameter int IMEM_DEPTH = 1024,
    parameter int DMEM_DEPTH = 1024,
    parameter     IMEM_INIT  = "",  // memory images (hex) to preload; a board
    parameter     DMEM_INIT  = "",  // top supplies them (see imem/dmem.sv)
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

    riscv core (

        .clk        ( clk        ),
        .clr        ( rst        ),
        .RD_instr   ( RD_instr   ),
        .RD_data    ( RD_data    ),
        .IMemAddr   ( IMemAddr   ),
        .DMemAddrE  ( DMemAddrE  ),
        .DMemWriteE ( DMemWriteE ),
        .DMemWDataE ( DMemWDataE ),
        .DMemBEE    ( DMemBEE    ),

        // Observation-only outputs, for the RTL testbench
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

    // ----------------------------------------------------------------
    // Memories
    logic        io_sel;   // this access is to a peripheral, not DMEM
    logic [31:0] dmem_rd;

    assign io_sel = (DMemAddrE[31:28] == 4'h4);

    imem #(.DEPTH(IMEM_DEPTH), .INIT_FILE(IMEM_INIT)) im (

        .clk ( clk      ),
        .a   ( IMemAddr ),
        .rd  ( RD_instr )

    );

    dmem #(.DEPTH(DMEM_DEPTH), .INIT_FILE(DMEM_INIT)) dm (

        .clk        ( clk                   ),
        .we         ( DMemWriteE & ~io_sel  ),
        .byteEnable ( DMemBEE               ),
        .a          ( DMemAddrE             ),
        .wd         ( DMemWDataE            ),
        .rd         ( dmem_rd               )

    );

    // ----------------------------------------------------------------
    // Peripherals
    localparam int CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD;

    logic        io_write;
    logic [1:0]  io_reg;
    logic [31:0] timer;
    logic        uart_busy;

    assign io_write = DMemWriteE & io_sel;
    assign io_reg   = DMemAddrE[3:2];

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) uart (

        .clk   ( clk                           ),
        .rst   ( rst                           ),
        .start ( io_write && io_reg == 2'd1    ),
        .data  ( DMemWDataE[7:0]               ),
        .busy  ( uart_busy                     ),
        .tx    ( uart_tx_o                     )

    );

    always_ff @(posedge clk) begin

        if (rst) begin
            leds  <= '0;
            timer <= '0;
        end else begin
            timer <= timer + 1'b1;
            if (io_write && io_reg == 2'd0) leds <= DMemWDataE[LED_BITS-1:0];
        end

    end

    // Synchronous read mux, lined up with DMEM's registered output.
    logic        io_sel_q;
    logic [31:0] io_rd_q;

    always_ff @(posedge clk) begin

        io_sel_q <= io_sel;

        case (io_reg)
            2'd0:    io_rd_q <= 32'(leds);
            2'd1:    io_rd_q <= {31'b0, uart_busy};
            2'd2:    io_rd_q <= timer;
            default: io_rd_q <= CLK_HZ;
        endcase

    end

    assign RD_data = io_sel_q ? io_rd_q : dmem_rd;

endmodule
