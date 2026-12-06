// The SoC's memory-mapped peripherals (see soc.sv for the map): LEDs, a
// UART transmitter, the clock rate, and the machine timer and interrupt
// lines the core's CSRs see (mtime, mtimecmp, msip, an external interrupt).
//
// The data access is registered as it leaves EX, then decoded, so a
// peripheral write takes effect a cycle after the store - in time for a
// load straight after it to see it, so software can't tell - and a read's
// data is ready in MEM, the cycle after EX, as the core expects. An access
// is only registered when the core's memory takes it (take: not stalled),
// so a stall can't repeat a write.
//
// Registers come in banks of four, at 0x4000_0000 + bank * 0x1_0000, so
// that the SoC's DMEM - which every store also writes, decoding only its
// low address bits - takes all of them in the same first 16 bytes.
//
//   bank 0  LEDS, UART, TIMER (mtime's low word), CLK_HZ
//   bank 1  MTIME, MTIMEH, MTIMECMP, MTIMECMPH
//   bank 2  MSIP, IRQ_EN
//
// mtime counts clock cycles. The timer interrupt is mtime >= mtimecmp,
// which starts at its maximum (no interrupt until software sets it); the
// software interrupt is MSIP bit 0; the external interrupt is the UART
// being ready to send, when IRQ_EN bit 0 enables it.
module soc_io #(

    parameter int CLK_HZ   = 12_000_000,
    parameter int BAUD     = 115_200,
    parameter int LED_BITS = 7

) (

    input  logic                clk,
    input  logic                rst,

    // the access in EX
    input  logic                take,
    input  logic                write,
    input  logic [31:0]         addr,
    input  logic [31:0]         wdata,

    // the access in MEM: a peripheral's? and if so, its read data
    output logic                sel_q,
    output logic [31:0]         rd,

    output logic [LED_BITS-1:0] leds,
    output logic                uart_tx_o,

    // to the core
    output logic [63:0]         mtime,
    output logic                irq_timer,
    output logic                irq_software,
    output logic                irq_external

);

    localparam int CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD;

    logic        store_q;     // the access registered out of EX: a store?
    logic [3:0]  region_q;    //   its address's top bits
    logic [1:0]  bank_q;      //   which bank of registers
    logic [1:0]  io_reg_q;    //   which register in it
    logic [31:0] wdata_q;     //   store data

    always_ff @(posedge clk) begin

        if (rst)       store_q <= 1'b0;
        else if (take) store_q <= write;

        if (take) begin
            region_q <= addr[31:28];
            bank_q   <= addr[17:16];
            io_reg_q <= addr[3:2];
            wdata_q  <= wdata;
        end

    end

    assign sel_q = (region_q == 4'h4);

    logic wr;
    logic [3:0] wsel; // {bank, register} written

    assign wr   = take && store_q && sel_q;
    assign wsel = {bank_q, io_reg_q};

    logic        uart_busy;
    logic [63:0] mtimecmp;
    logic        msip, uart_irq_en;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) uart (

        .clk   ( clk                    ),
        .rst   ( rst                    ),
        .start ( wr && wsel == 4'b0001  ),
        .data  ( wdata_q[7:0]           ),
        .busy  ( uart_busy              ),
        .tx    ( uart_tx_o              )

    );

    always_ff @(posedge clk) begin

        if (rst) begin

            leds         <= '0;
            mtime        <= '0;
            mtimecmp     <= '1;
            msip         <= 1'b0;
            uart_irq_en  <= 1'b0;
            irq_timer    <= 1'b0;

        end else begin

            if (wr && wsel == 4'b0000) leds <= wdata_q[LED_BITS-1:0];

            if (wr && wsel == 4'b0100)      mtime <= {mtime[63:32], wdata_q};
            else if (wr && wsel == 4'b0101) mtime <= {wdata_q, mtime[31:0]};
            else                            mtime <= mtime + 64'd1;

            if (wr && wsel == 4'b0110) mtimecmp[31:0]  <= wdata_q;
            if (wr && wsel == 4'b0111) mtimecmp[63:32] <= wdata_q;
            if (wr && wsel == 4'b1000) msip            <= wdata_q[0];
            if (wr && wsel == 4'b1001) uart_irq_en     <= wdata_q[0];

            // registered, to keep the 64-bit compare off the core's paths
            irq_timer <= mtime >= mtimecmp;

        end

    end

    assign irq_software = msip;
    assign irq_external = uart_irq_en & ~uart_busy;

    // Reads, picked in MEM from the registered access. A store just ahead of
    // the load has taken effect by then (its write is in the load's EX cycle).
    always_comb begin

        case ({bank_q, io_reg_q})
            4'b0000: rd = 32'(leds);
            4'b0001: rd = {31'b0, uart_busy};
            4'b0010: rd = mtime[31:0];
            4'b0011: rd = CLK_HZ;
            4'b0100: rd = mtime[31:0];
            4'b0101: rd = mtime[63:32];
            4'b0110: rd = mtimecmp[31:0];
            4'b0111: rd = mtimecmp[63:32];
            4'b1000: rd = {31'b0, msip};
            4'b1001: rd = {31'b0, uart_irq_en};
            default: rd = 32'b0;
        endcase

    end

endmodule // soc_io
