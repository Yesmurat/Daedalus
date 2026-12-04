// iCEBreaker board top: the SoC (soc/soc.sv) clocked from the 12 MHz
// oscillator through the PLL, its UART on the FTDI serial port, and its LEDs
// on the PMOD2 snap-off board's LED1-5 plus the on-board red and green LEDs.
//
// Reset comes from configuration (a short power-on counter, started once
// the PLL locks) or the user button BTN_N.
module icebreaker_top #(

    parameter IMEM_INIT = "build/imem.hex", // relative to where Yosys/the sim runs
    parameter DMEM_INIT = "build/dmem.hex"

) (

    input  logic CLK,     // 12 MHz oscillator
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

    // Core clock: the oscillator multiplied by the PLL. Settings from
    // `icepll -i 12 -o <MHz>`, which also checks the PLL's limits. nextpnr
    // works out the resulting frequency from these (icebreaker.pcf gives it
    // the 12 MHz input) and fails the build if the design can't meet it.
    localparam int PLL_DIVR         = 0;
    localparam int PLL_DIVF         = 45;
    localparam int PLL_DIVQ         = 5;
    localparam int PLL_FILTER_RANGE = 1;

    localparam int CLK_HZ = 12_000_000 * (PLL_DIVF + 1) / ((PLL_DIVR + 1) << PLL_DIVQ);

    logic clk, pll_lock;

    // Unused pins (external feedback, dynamic delay, test interface) are
    // left unconnected, as the cell allows.
    /* verilator lint_off PINMISSING */
    SB_PLL40_PAD #(

        .FEEDBACK_PATH ( "SIMPLE"                 ),
        .DIVR          ( 4'(PLL_DIVR)             ),
        .DIVF          ( 7'(PLL_DIVF)             ),
        .DIVQ          ( 3'(PLL_DIVQ)             ),
        .FILTER_RANGE  ( 3'(PLL_FILTER_RANGE)     )

    ) pll (

        .PACKAGEPIN   ( CLK      ),
        .PLLOUTGLOBAL ( clk      ),
        .LOCK         ( pll_lock ),
        .BYPASS       ( 1'b0     ),
        .RESETB       ( 1'b1     )

    );
    /* verilator lint_on PINMISSING */

    // Power-on reset: held until the PLL has locked, then for 15 more
    // cycles. LOCK isn't synchronous to the clock, hence the two flops. The
    // initial values are what the flops hold right after configuration
    // (iCE40 flops start at zero), not a simulation-only convenience.
    logic [1:0] lock_sync;
    logic [3:0] por_count;
    logic       por_done;

    initial begin
        lock_sync = '0;
        por_count = '0;
    end

    assign por_done = &por_count;

    always_ff @(posedge clk) begin

        lock_sync <= {lock_sync[0], pll_lock};

        if (!lock_sync[1])  por_count <= '0;
        else if (!por_done) por_count <= por_count + 1'b1;

    end

    // The button is asynchronous: two flops before it can reset anything.
    logic [1:0] btn_sync;

    always_ff @(posedge clk) btn_sync <= {btn_sync[0], ~BTN_N};

    logic rst;
    assign rst = ~por_done | btn_sync[1];

    logic [6:0] leds;

    soc #(

        .CLK_HZ    ( CLK_HZ     ),
        .BAUD      ( 115_200    ),
        .IMEM_INIT ( IMEM_INIT  ),
        .DMEM_INIT ( DMEM_INIT  ),
        .LED_BITS  ( 7          )

    ) u_soc (

        .clk       ( clk  ),
        .rst       ( rst  ),
        .leds      ( leds ),
        .uart_tx_o ( TX   )

    );

    assign {LED5, LED4, LED3, LED2, LED1} = leds[4:0];
    assign LEDR_N = ~leds[5];
    assign LEDG_N = ~leds[6];

endmodule
