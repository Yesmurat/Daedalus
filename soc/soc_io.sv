/*
The SoC's peripherals (map in soc.sv), in banks of four registers 64 KB
apart, 0x4000_0000-0x4002_FFFF: an access elsewhere does nothing and is
reported (err_q: a load or store access fault). The access is
registered out of EX when taken. Interrupts: mtime >= mtimecmp (reset to
all ones), MSIP, and the UART being ready (if IRQ_EN). The registers are
32 bits wide; at XLEN 64 an access covers the aligned pair it's in, and
writes the ones its byte enables reach.
*/
module soc_io #(

    parameter int XLEN     = 32,
    parameter int CLK_HZ   = 12_000_000,
    parameter int BAUD     = 115_200,
    parameter int LED_BITS = 7

) (

    input  logic                clk,
    input  logic                rst,

    // the access in EX
    input  logic                take,
    input  logic                write,
    input  logic [XLEN-1:0]     addr,
    input  logic [XLEN-1:0]     wdata,  // 	on the byte lanes it's for
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [XLEN/8-1:0]   be,     // 	RV64: which registers of a pair
    /* verilator lint_on UNUSEDSIGNAL */

    // the access in MEM: a peripheral's? and if so, its read data
    output logic                sel_q,
    output logic                err_q,  // 	outside the peripherals' map
    output logic [XLEN-1:0]     rd,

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
    logic [XLEN-1:0]   wdata_q; // 	store data
    logic [XLEN/8-1:0] be_q;

    always_ff @(posedge clk) begin

        if (rst)       store_q <= 1'b0;
        else if (take) store_q <= write;

        if (take) begin
            region_q <= addr[31:28];
            mapped_q <= addr[27:18] == 10'b0 && addr[17:16] != 2'b11;
            bank_q   <= addr[17:16];
            io_reg_q <= addr[3:2];
            wdata_q  <= wdata;
            be_q     <= be;
        end

    end

    assign sel_q = (region_q == 4'h4);
    assign err_q = sel_q && !mapped_q;

    logic       wr;
    logic [3:0] sel; // {bank, register} accessed

    assign wr  = take && store_q && sel_q && mapped_q;
    assign sel = {bank_q, io_reg_q};

    // The registers written, and the data for even and odd ones
    logic [15:0] written;
    logic [31:0] lo, hi;

    always_comb
        for (int r = 0; r < 16; r++)
            if (XLEN == 64) written[r] = wr && 3'(r >> 1) == sel[3:1] && be_q[4 * (r % 2)];
            else            written[r] = wr && 4'(r) == sel;

    assign lo = wdata_q[31:0];
    assign hi = wdata_q[XLEN-1 -: 32];

    logic        uart_busy;
    logic [63:0] mtimecmp;
    logic        msip, uart_irq_en;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) uart (

        .clk   ( clk                    ),
        .rst   ( rst                    ),
        .start ( written[1]             ),
        .data  ( hi[7:0]                ),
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

            if (written[0]) leds <= lo[LED_BITS-1:0];

            if (written[4] || written[5]) mtime <= {written[5] ? hi : mtime[63:32], written[4] ? lo : mtime[31:0]};
            else                          mtime <= mtime + 64'd1;

            if (written[6]) mtimecmp[31:0]  <= lo;
            if (written[7]) mtimecmp[63:32] <= hi;
            if (written[8]) msip            <= lo[0];
            if (written[9]) uart_irq_en     <= hi[0];

            // registered, to keep the 64-bit compare off the core's paths
            irq_timer <= mtime >= mtimecmp;

        end

    end

    assign irq_software = msip;
    assign irq_external = uart_irq_en & ~uart_busy;

    // Reads, from the registered access; a store just ahead has landed by then
    logic [31:0] regs [16];

    always_comb begin

        for (int r = 0; r < 16; r++) regs[r] = 32'b0;

        regs[0] = 32'(leds);
        regs[1] = {31'b0, uart_busy};
        regs[2] = mtime[31:0];
        regs[3] = CLK_HZ;
        regs[4] = mtime[31:0];
        regs[5] = mtime[63:32];
        regs[6] = mtimecmp[31:0];
        regs[7] = mtimecmp[63:32];
        regs[8] = {31'b0, msip};
        regs[9] = {31'b0, uart_irq_en};

    end

    if (XLEN == 64) begin : g_pair
        assign rd = {regs[{sel[3:1], 1'b1}], regs[{sel[3:1], 1'b0}]};
    end

    else begin : g_word
        assign rd = regs[sel];
    end

endmodule // soc_io
