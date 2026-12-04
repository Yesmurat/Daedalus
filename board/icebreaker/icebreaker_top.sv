// iCEBreaker board top: the SoC (soc/soc.sv) on the 12 MHz oscillator, its
// UART on the FTDI serial port, and its LEDs on the PMOD2 snap-off board's
// LED1-5 plus the on-board red and green LEDs.
//
// Reset comes from configuration (a short power-on counter - iCE40
// flip-flops start at zero once configured) or the user button BTN_N.
module icebreaker_top #(

    parameter IMEM_INIT = "build/imem.hex", // relative to where Yosys/the sim runs
    parameter DMEM_INIT = "build/dmem.hex"

) (

    input  logic CLK,     // 12 MHz
    input  logic BTN_N,   // user button, active low
    output logic TX,      // UART to the host (FTDI channel B)
    output logic LED1,    // PMOD2 snap-off LEDs, active high
    output logic LED2,
    output logic LED3,
    output logic LED4,
    output logic LED5,
    output logic LEDR_N,  // on-board red/green LEDs, active low
    output logic LEDG_N

);

    // Power-on reset: held until the counter saturates. The initial value is
    // what the flops hold right after configuration (iCE40 flops start at
    // zero), not a simulation-only convenience.
    logic [3:0] por_count;
    logic       por_done;

    initial por_count = '0;

    assign por_done = &por_count;

    always_ff @(posedge CLK)
        if (!por_done) por_count <= por_count + 1'b1;

    // The button is asynchronous: two flops before it can reset anything.
    logic [1:0] btn_sync;

    always_ff @(posedge CLK) btn_sync <= {btn_sync[0], ~BTN_N};

    logic rst;
    assign rst = ~por_done | btn_sync[1];

    logic [6:0] leds;

    soc #(

        .CLK_HZ    ( 12_000_000 ),
        .BAUD      ( 115_200    ),
        .IMEM_INIT ( IMEM_INIT  ),
        .DMEM_INIT ( DMEM_INIT  ),
        .LED_BITS  ( 7          )

    ) u_soc (

        .clk       ( CLK  ),
        .rst       ( rst  ),
        .leds      ( leds ),
        .uart_tx_o ( TX   )

    );

    assign {LED5, LED4, LED3, LED2, LED1} = leds[4:0];
    assign LEDR_N = ~leds[5];
    assign LEDG_N = ~leds[6];

endmodule
