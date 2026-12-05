// Benchmark top: the SoC (soc/soc.sv) plus counters that break the run's
// clock cycles down by where they go, read by bench/sim_main.cpp.
// Simulation only.
//
// The counters watch the core's pipeline through hierarchical references,
// so the core itself carries nothing for them. Each counts per instruction
// in EX that is on the right path - a taken branch or jump in MEM
// (PCSrcM) squashes the one in EX, so those cycles are skipped.
//
// Cycle costs, given how the pipeline works (see rtl/riscv.sv): a branch or
// jump predicted correctly at fetch (rtl/common/branch_predict.sv) costs
// nothing; a mispredicted branch or a jalr redirects fetch from MEM,
// discarding the 3 instructions fetched behind it; a load-use stall costs
// 1 cycle (as does an instruction using the result of the multiply, lui,
// jal or jalr just ahead of it - see rtl/control/hazard.sv - counted with
// them); a divide holds EX for 34 cycles, 33 of them stalls.
module bench_top #(

    parameter int CLK_HZ     = 16_875_000,
    parameter int BAUD       = 115_200,
    parameter int IMEM_DEPTH = 8192,
    parameter int DMEM_DEPTH = 4096,
    parameter     IMEM_INIT  = "",
    parameter     DMEM_INIT  = ""

) (

    input  logic        clk,
    input  logic        rst,
    output logic        uart_tx_o,

    output logic [63:0] cycles,          // since reset
    output logic [63:0] load_use_stalls, // cycles
    output logic [63:0] div_stalls,      // cycles a divide held EX
    output logic [63:0] mispredicts,     // conditional branches predicted wrong
    output logic [63:0] jal_count,       // jal
    output logic [63:0] jalr_count,      // jalr
    output logic [63:0] br_fwd_taken,    // conditional branches, by direction
    output logic [63:0] br_fwd_not,      //   (forward / backward) and outcome
    output logic [63:0] br_bwd_taken,
    output logic [63:0] br_bwd_not,
    output logic [63:0] redirects        // cycles with PCSrcM: should equal the
                                         //   mispredicts plus jalr
);

    /* verilator lint_off PINCONNECTEMPTY */
    soc #(

        .CLK_HZ     ( CLK_HZ     ),
        .BAUD       ( BAUD       ),
        .IMEM_DEPTH ( IMEM_DEPTH ),
        .DMEM_DEPTH ( DMEM_DEPTH ),
        .IMEM_INIT  ( IMEM_INIT  ),
        .DMEM_INIT  ( DMEM_INIT  )

    ) u_soc (

        .clk       ( clk       ),
        .rst       ( rst       ),
        .leds      (           ),
        .uart_tx_o ( uart_tx_o )

    );
    /* verilator lint_on PINCONNECTEMPTY */

    // The instruction in EX, if it's on the right path.
    logic ex_valid, branch, taken, predicted, backward, jump, jump_reg, stall;

    assign ex_valid = ~u_soc.core.dp.PCSrcM;
    assign branch   = ex_valid & u_soc.core.dp.BranchE;
    assign taken     = u_soc.core.dp.branchTakenE;
    assign predicted = u_soc.core.dp.predTakenE;
    assign backward = u_soc.core.dp.ImmExtE[31];
    assign jump     = ex_valid & u_soc.core.dp.JumpE;
    assign jump_reg = u_soc.core.dp.jumpRegE;
    assign stall    = u_soc.core.hu.StallF & ~u_soc.core.hu.StallE; // load-use, unless squashed

    always_ff @(posedge clk) begin

        if (rst) begin
            cycles          <= '0;
            load_use_stalls <= '0;
            div_stalls      <= '0;
            mispredicts     <= '0;
            jal_count       <= '0;
            jalr_count      <= '0;
            br_fwd_taken    <= '0;
            br_fwd_not      <= '0;
            br_bwd_taken    <= '0;
            br_bwd_not      <= '0;
            redirects       <= '0;
        end else begin
            cycles <= cycles + 1;
            if (stall)                           load_use_stalls <= load_use_stalls + 1;
            if (u_soc.core.hu.StallE)            div_stalls      <= div_stalls + 1;
            if (branch && taken != predicted)    mispredicts     <= mispredicts + 1;
            if (jump && !jump_reg)               jal_count       <= jal_count + 1;
            if (jump && jump_reg)                jalr_count      <= jalr_count + 1;
            if (branch && !backward && taken)    br_fwd_taken    <= br_fwd_taken + 1;
            if (branch && !backward && !taken)   br_fwd_not      <= br_fwd_not + 1;
            if (branch && backward && taken)     br_bwd_taken    <= br_bwd_taken + 1;
            if (branch && backward && !taken)    br_bwd_not      <= br_bwd_not + 1;
            if (!ex_valid)                       redirects       <= redirects + 1;
        end

    end

endmodule
