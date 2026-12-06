// A minimal SoC around the core: instruction and data memory (block RAM,
// preloaded at configuration) and a few memory-mapped peripherals.
//
// Memory map (only the address bits needed to tell these apart decode):
//
//   0x8000_0000  IMEM, IMEM_DEPTH words - code; the reset vector. Only
//                fetched: the data bus can't read it, so constant data
//                lives in DMEM (see soc/sw/link.ld).
//   0x8001_0000  DMEM, DMEM_DEPTH words - .rodata/.data/.bss and the stack.
//                Its first 4 words also take every peripheral store (see
//                the dmem below), so software leaves them unused.
//   0x4000_0000  LEDS     R/W  leds output (low LED_BITS bits)
//   0x4000_0004  UART     W: send the low byte (dropped while busy)
//                         R: bit 0 = transmitter busy
//   0x4000_0008  TIMER    R    clock cycles since reset
//   0x4000_000C  CLK_HZ   R    the clock frequency, so firmware can time
//                              itself without hard-coding it
//
// A load from either returns its data in MEM, the cycle after EX, as the
// core expects (see riscv.sv): DMEM because it reads synchronously, the
// peripherals because their access is registered on the way (see below).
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
        .IMemStall  ( 1'b0       ), // block RAM: always answers in a cycle
        .DMemStall  ( 1'b0       ),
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
    // which soc/sw/link.ld leaves unused for that reason.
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
    // Peripherals
    //
    // Decoded a cycle late for the same reason: the access is registered
    // as it leaves EX, then decoded, so a peripheral write takes effect a
    // cycle after the store - in time for a load straight after it to see
    // it (below), so software can't tell.
    localparam int CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD;

    logic        store_q;     // the access registered out of EX: a store?
    logic [3:0]  region_q;    //   its address's top bits
    logic [1:0]  io_reg_q;    //   which peripheral register
    logic [31:0] wdata_q;     //   store data
    logic        io_sel_q;    // that access was to a peripheral, not DMEM

    always_ff @(posedge clk) begin

        if (rst) store_q <= 1'b0;
        else     store_q <= DMemWriteE;

        region_q <= DMemAddrE[31:28];
        io_reg_q <= DMemAddrE[3:2];
        wdata_q  <= DMemWDataE;

    end

    assign io_sel_q = (region_q == 4'h4);

    logic        led_wr, uart_wr;
    logic [31:0] timer;
    logic        uart_busy;

    assign led_wr  = store_q && io_sel_q && io_reg_q == 2'd0;
    assign uart_wr = store_q && io_sel_q && io_reg_q == 2'd1;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) uart (

        .clk   ( clk           ),
        .rst   ( rst           ),
        .start ( uart_wr       ),
        .data  ( wdata_q[7:0]  ),
        .busy  ( uart_busy     ),
        .tx    ( uart_tx_o     )

    );

    always_ff @(posedge clk) begin

        if (rst) begin
            leds  <= '0;
            timer <= '0;
        end else begin
            timer <= timer + 1'b1;
            if (led_wr) leds <= wdata_q[LED_BITS-1:0];
        end

    end

    // Peripheral reads, lined up with DMEM's registered output: picked in
    // MEM from the registered access. A store just ahead of the load has
    // taken effect by then (its write is in the load's EX cycle).
    logic [31:0] io_rd;

    always_comb begin

        case (io_reg_q)
            2'd0:    io_rd = 32'(leds);
            2'd1:    io_rd = {31'b0, uart_busy};
            2'd2:    io_rd = timer;
            default: io_rd = CLK_HZ;
        endcase

    end

    assign RD_data = io_sel_q ? io_rd : dmem_rd;

endmodule
