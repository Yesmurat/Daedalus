// The SoC's memory-mapped peripherals (see soc.sv for the map): LEDs, a
// UART transmitter, a cycle timer and the clock rate.
//
// The data access is registered as it leaves EX, then decoded, so a
// peripheral write takes effect a cycle after the store - in time for a
// load straight after it to see it, so software can't tell - and a read's
// data is ready in MEM, the cycle after EX, as the core expects. An access
// is only registered when the core's memory takes it (take: not stalled),
// so a stall can't repeat a write.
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
    output logic                uart_tx_o

);

    localparam int CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD;

    logic        store_q;     // the access registered out of EX: a store?
    logic [3:0]  region_q;    //   its address's top bits
    logic [1:0]  io_reg_q;    //   which peripheral register
    logic [31:0] wdata_q;     //   store data

    always_ff @(posedge clk) begin

        if (rst)       store_q <= 1'b0;
        else if (take) store_q <= write;

        if (take) begin
            region_q <= addr[31:28];
            io_reg_q <= addr[3:2];
            wdata_q  <= wdata;
        end

    end

    assign sel_q = (region_q == 4'h4);

    logic        led_wr, uart_wr;
    logic [31:0] timer;
    logic        uart_busy;

    assign led_wr  = take && store_q && sel_q && io_reg_q == 2'd0;
    assign uart_wr = take && store_q && sel_q && io_reg_q == 2'd1;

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

    // Reads, picked in MEM from the registered access. A store just ahead of
    // the load has taken effect by then (its write is in the load's EX cycle).
    always_comb begin

        case (io_reg_q)
            2'd0:    rd = 32'(leds);
            2'd1:    rd = {31'b0, uart_busy};
            2'd2:    rd = timer;
            default: rd = CLK_HZ;
        endcase

    end

endmodule // soc_io
