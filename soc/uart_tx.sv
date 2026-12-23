/*
UART transmitter, 8N1: one start bit, 8 data bits LSB first, one stop
bit. Pulse `start` for a cycle with `data` while `busy` is low to send a
byte; a start while busy is ignored. `tx` idles high.
*/
module uart_tx #(

    parameter int CLKS_PER_BIT = 104 // clock frequency / baud rate

) (

    input  logic       clk,
    input  logic       rst,
    input  logic       start,
    input  logic [7:0] data,
    output logic       busy,
    output logic       tx

);

    localparam int CW = $clog2(CLKS_PER_BIT);

    logic [9:0]    frame;   // {stop, data[7:0], start}, shifted out LSB first
    logic [3:0]    bits_left;
    logic [CW-1:0] clk_count;

    assign busy = (bits_left != 0);

    always_ff @(posedge clk) begin

        if (rst) begin

            tx        <= 1'b1;
            bits_left <= 4'd0;
            clk_count <= '0;

        end

        else if (!busy) begin

            if (start) begin
                frame     <= {1'b1, data, 1'b0};
                bits_left <= 4'd10;
                clk_count <= '0;
            end

        end

        else if (clk_count == 0) begin

            // Start of a bit period: drive the next bit for CLKS_PER_BIT clocks.
            tx        <= frame[0];
            frame     <= frame >> 1;
            clk_count <= CW'(CLKS_PER_BIT - 1);

        end

        else begin

            clk_count <= clk_count - 1'b1;
            if (clk_count == 1) bits_left <= bits_left - 1'b1;

        end

    end

endmodule // uart_tx
