/*
The SoC's peripherals (map in soc.sv), in banks of four registers 64 KB
apart, 0x4000_0000-0x4002_FFFF: an access elsewhere does nothing and is
reported (err_q: a load or store access fault). The access is
registered out of EX when taken. Interrupts: mtime >= mtimecmp (reset to
all ones), MSIP, and the UART being ready (if IRQ_EN).
*/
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
    output logic                err_q,  // 	outside the peripherals' map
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
    logic [3:0]  region_q;    // 	its address's top bits
    logic        mapped_q;    // 	in a bank of the map
    logic [1:0]  bank_q;      // 	which bank of registers
    logic [1:0]  io_reg_q;    // 	which register in it
    logic [31:0] wdata_q;     // 	store data

    always_ff @(posedge clk) begin

        if (rst)       store_q <= 1'b0;
        else if (take) store_q <= write;

        if (take) begin
            region_q <= addr[31:28];
            mapped_q <= addr[27:18] == 10'b0 && addr[17:16] != 2'b11;
            bank_q   <= addr[17:16];
            io_reg_q <= addr[3:2];
            wdata_q  <= wdata;
        end

    end

    assign sel_q = (region_q == 4'h4);
    assign err_q = sel_q && !mapped_q;

    logic wr;
    logic [3:0] wsel; // {bank, register} written

    assign wr   = take && store_q && sel_q && mapped_q;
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

        end

        else begin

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

    // Reads, from the registered access; a store just ahead has landed by then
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
