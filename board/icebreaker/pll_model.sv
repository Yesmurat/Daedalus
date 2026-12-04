// Simulation stand-in for the iCE40 PLL (SB_PLL40_PAD), which Yosys's cell
// library only declares as a black box. Simulation only: the board sims
// list it, the bitstream build doesn't.
//
// It passes the input straight through: the testbench toggles CLK once per
// core clock cycle, standing for the PLL's output, and keeps time in those
// cycles (see sim_main.cpp). LOCK rises after a few cycles, so the reset
// sequence that waits for it is exercised. Same ports and parameters as the
// real cell, so it also slots into the synthesized netlist.
/* verilator lint_off DECLFILENAME */
/* verilator lint_off UNUSEDPARAM */
module SB_PLL40_PAD #(

    parameter       FEEDBACK_PATH                  = "SIMPLE",
    parameter       DELAY_ADJUSTMENT_MODE_FEEDBACK = "FIXED",
    parameter       DELAY_ADJUSTMENT_MODE_RELATIVE = "FIXED",
    parameter [0:0] SHIFTREG_DIV_MODE              = 1'b0,
    parameter [3:0] FDA_FEEDBACK                   = 4'b0000,
    parameter [3:0] FDA_RELATIVE                   = 4'b0000,
    parameter       PLLOUT_SELECT                  = "GENCLK",
    parameter [3:0] DIVR                           = 4'b0000,
    parameter [6:0] DIVF                           = 7'b0000000,
    parameter [2:0] DIVQ                           = 3'b000,
    parameter [2:0] FILTER_RANGE                   = 3'b000,
    parameter [0:0] ENABLE_ICEGATE                 = 1'b0,
    parameter [0:0] TEST_MODE                      = 1'b0,
    parameter       EXTERNAL_DIVIDE_FACTOR         = 1

) (

    input  logic       PACKAGEPIN,
    output logic       PLLOUTCORE,
    output logic       PLLOUTGLOBAL,
    input  logic       EXTFEEDBACK,
    input  logic [7:0] DYNAMICDELAY,
    output logic       LOCK,
    input  logic       BYPASS,
    input  logic       RESETB,
    input  logic       LATCHINPUTVALUE,
    output logic       SDO,
    input  logic       SDI,
    input  logic       SCLK

);

    /* verilator lint_off UNUSEDSIGNAL */
    logic unused;
    assign unused = &{1'b0, EXTFEEDBACK, DYNAMICDELAY, BYPASS, RESETB,
                      LATCHINPUTVALUE, SDI, SCLK};
    /* verilator lint_on UNUSEDSIGNAL */

    assign PLLOUTCORE   = PACKAGEPIN;
    assign PLLOUTGLOBAL = PACKAGEPIN;
    assign SDO          = 1'b0;

    logic [2:0] lock_count;

    initial lock_count = '0;

    always_ff @(posedge PACKAGEPIN)
        if (!LOCK) lock_count <= lock_count + 1'b1;

    assign LOCK = &lock_count;

endmodule
/* verilator lint_on UNUSEDPARAM */
/* verilator lint_on DECLFILENAME */
