// Benchmark top: the SoC (soc/soc.sv), or with CACHED the SoC with caches
// (soc/cached_soc.sv), plus counters that break the run's clock cycles
// down by where they go, read by bench/sim_main.cpp. Simulation only.
//
// The counters watch the core's pipeline through hierarchical references,
// so the core itself carries nothing for them. Each counts per instruction
// in EX that is on the right path - a redirect from MEM (RedirectM: a taken
// branch or jump, a trap, an interrupt or mret) squashes the one in EX, so
// those cycles are skipped.
//
// Cycle costs, given how the pipeline works (see rtl/riscv.sv): a branch or
// jump predicted correctly at fetch (rtl/common/branch_predict.sv) costs
// nothing; a mispredicted branch or a jalr redirects fetch from MEM,
// discarding the 3 instructions fetched behind it, as does a trap, an
// interrupt or mret (rtl/common/csr.sv); a load-use stall costs
// 1 cycle (as does an instruction using the result of the multiply, lui,
// jal or jalr just ahead of it - see rtl/control/hazard.sv - counted with
// them); a divide holds EX for 34 cycles, 33 of them stalls (RV64: 66,
// and a multiply for 2 - counted with the divides).
//
// With caches, a data-cache stall freezes the whole pipeline: those cycles
// are counted as such and nothing else is (the instruction in EX is held,
// not repeated). An instruction-cache stall sends a bubble into decode
// each cycle it lasts, unless the pipeline is held up anyway.
module bench_top #(

    parameter int XLEN       = 64,
    parameter bit EARLY_RESTART = 1'b1, // the instruction cache's, with CACHED
    parameter bit PREFETCH      = 1'b0,
    parameter int CLK_HZ     = 16_875_000,
    parameter int BAUD       = 115_200,
    parameter int MEM_DEPTH  = 32768,
    parameter     MEM_INIT   = "",

    // CACHED: the SoC with caches, configured by the rest
    parameter bit CACHED       = 1'b0,
    parameter int ICACHE_BYTES = 4096,
    parameter int DCACHE_BYTES = 4096,
    parameter int LINE_BYTES   = 16,
    parameter bit WRITE_BACK   = 1'b1,
    parameter int WB_DEPTH     = 4,
    parameter int ICACHE_WAYS  = 4,
    parameter int DCACHE_WAYS  = 2,
    parameter int MEM_LATENCY  = 10

) (

    input  logic        clk,
    input  logic        rst,
    output logic        uart_tx_o,

    output logic [63:0] cycles,          // since reset
    output logic [63:0] load_use_stalls, // cycles
    output logic [63:0] mul_use_stalls,  //   of them, waiting on a multiply
    output logic [63:0] div_stalls,      // cycles a divide held EX
    output logic [63:0] mispredicts,     // conditional branches predicted wrong
    output logic [63:0] jal_count,       // jal
    output logic [63:0] jalr_count,      // jalr that redirected: not a predicted return
    output logic [63:0] br_fwd_taken,    // conditional branches, by direction
    output logic [63:0] br_fwd_not,      //   (forward / backward) and outcome
    output logic [63:0] br_bwd_taken,
    output logic [63:0] br_bwd_not,
    output logic [63:0] redirects,       // cycles with PCSrcM: should equal the
                                         //   mispredicts plus jalr
    output logic [63:0] trap_redirects,  // traps, interrupts and mret (and not PCSrcM)
    output logic [63:0] icache_bubbles,  // cycles an instruction-cache miss held fetch
    output logic [63:0] dcache_load_stalls,  // cycles frozen on data-cache misses
    output logic [63:0] dcache_store_stalls, //   and on a full write buffer (write-through)
    output logic [63:0] io_stalls,       // cycles frozen on I/O accesses (AXI4-Lite)
    output logic [63:0] icache_misses,   // line fills
    output logic [63:0] dcache_misses,
    output logic [63:0] dcache_writebacks, // dirty lines written back (write-back)

    // Each branch and jump on the right path, as it leaves EX (+BTRACE)
    output logic        bt_valid,
    output logic [63:0] bt_pc,
    output logic [63:0] bt_target,
    output logic        bt_taken,

    // Each load and store the data memory takes (+DTRACE)
    output logic        dt_valid,
    output logic [63:0] dt_pc,
    output logic [63:0] dt_addr,
    output logic        dt_load,

    // Each instruction on the right path, as it leaves EX (+ITRACE)
    output logic        it_valid,
    output logic [63:0] it_pc,
    output logic        it_redirect      // it will redirect fetch from MEM
);

    // The memory system's events (none without caches)
    logic istall, dstall, dstall_store, iostall, ifill, dfill, dwback;

    // The pipeline's signals the counters follow (riscv.sv's datapath and
    // hazard unit), from whichever SoC this is
    logic pcsrc_m, redirect_m, branch_e, taken_e, pred_e, imm_msb_e, jump_e, jumpreg_e;
    logic lw_stall, div_busy, front_stall, pcsrc_e, mul_e;
    logic [XLEN-1:0] pc_e, target_e, daddr_e;
    logic            dread_e, dwrite_e, valid_e;

    /* verilator lint_off PINCONNECTEMPTY */
    if (CACHED) begin : sys

        cached_soc #(

            .XLEN         ( XLEN         ),
            .EARLY_RESTART ( EARLY_RESTART ),
            .PREFETCH     ( PREFETCH     ),
            .CLK_HZ       ( CLK_HZ       ),
            .BAUD         ( BAUD         ),
            .ICACHE_BYTES ( ICACHE_BYTES ),
            .DCACHE_BYTES ( DCACHE_BYTES ),
            .LINE_BYTES   ( LINE_BYTES   ),
            .WRITE_BACK   ( WRITE_BACK   ),
            .WB_DEPTH     ( WB_DEPTH     ),
            .ICACHE_WAYS  ( ICACHE_WAYS  ),
            .DCACHE_WAYS  ( DCACHE_WAYS  ),
            .MEM_LATENCY  ( MEM_LATENCY  ),
            .MEM_DEPTH    ( MEM_DEPTH    ),
            .MEM_INIT     ( MEM_INIT     )

        ) u_soc (

            .clk       ( clk       ),
            .rst       ( rst       ),
            .leds      (           ),
            .uart_tx_o ( uart_tx_o )

        );

        assign istall       = u_soc.core.IMemStall;
        assign dstall       = u_soc.core.DMemStall;
        assign iostall      = u_soc.core.io_stall;
        assign dstall_store = u_soc.core.mem.dc.full_stall;
        assign ifill        = u_soc.core.mem.arb.i_req_valid && u_soc.core.mem.arb.i_req_ready;
        assign dfill        = u_soc.core.mem.arb.d_req_valid && u_soc.core.mem.arb.d_req_ready && !u_soc.core.mem.arb.d_req_write;
        assign dwback       = u_soc.core.mem.arb.d_req_valid && u_soc.core.mem.arb.d_req_ready && u_soc.core.mem.arb.d_req_line;

        assign pcsrc_m     = u_soc.core.cpu.dp.PCSrcM;
        assign redirect_m  = u_soc.core.cpu.dp.RedirectM;
        assign branch_e    = u_soc.core.cpu.dp.BranchE;
        assign taken_e     = u_soc.core.cpu.dp.branchTakenE;
        assign pred_e      = u_soc.core.cpu.dp.predTakenE;
        assign imm_msb_e   = u_soc.core.cpu.dp.ImmExtE[XLEN-1];
        assign jump_e      = u_soc.core.cpu.dp.JumpE;
        assign jumpreg_e   = u_soc.core.cpu.dp.jumpRegE;
        assign pcsrc_e     = u_soc.core.cpu.dp.PCSrcE;
        assign mul_e       = u_soc.core.cpu.dp.MulE & u_soc.core.cpu.dp.ValidE;
        assign lw_stall    = u_soc.core.cpu.hu.lwStall;
        assign div_busy    = u_soc.core.cpu.hu.BusyE;
        assign front_stall = u_soc.core.cpu.hu.frontStall;
        assign pc_e        = u_soc.core.cpu.dp.PCE;
        assign target_e    = u_soc.core.cpu.dp.PCTargetE;
        assign daddr_e     = u_soc.core.cpu.dp.DMemAddrE;
        assign dread_e     = u_soc.core.cpu.dp.DMemReadE;
        assign dwrite_e    = u_soc.core.cpu.dp.DMemWriteE;
        assign valid_e     = u_soc.core.cpu.dp.ValidE;

    end else begin : sys

        soc #(

            .XLEN       ( XLEN       ),
            .CLK_HZ     ( CLK_HZ     ),
            .BAUD       ( BAUD       ),
            .MEM_DEPTH  ( MEM_DEPTH  ),
            .MEM_INIT   ( MEM_INIT   )

        ) u_soc (

            .clk       ( clk       ),
            .rst       ( rst       ),
            .leds      (           ),
            .uart_tx_o ( uart_tx_o )

        );

        assign istall       = 1'b0;
        assign dstall       = 1'b0;
        assign iostall      = 1'b0;
        assign dstall_store = 1'b0;
        assign ifill        = 1'b0;
        assign dfill        = 1'b0;
        assign dwback       = 1'b0;

        assign pcsrc_m     = u_soc.core.dp.PCSrcM;
        assign redirect_m  = u_soc.core.dp.RedirectM;
        assign branch_e    = u_soc.core.dp.BranchE;
        assign taken_e     = u_soc.core.dp.branchTakenE;
        assign pred_e      = u_soc.core.dp.predTakenE;
        assign imm_msb_e   = u_soc.core.dp.ImmExtE[XLEN-1];
        assign jump_e      = u_soc.core.dp.JumpE;
        assign jumpreg_e   = u_soc.core.dp.jumpRegE;
        assign pcsrc_e     = u_soc.core.dp.PCSrcE;
        assign mul_e       = u_soc.core.dp.MulE & u_soc.core.dp.ValidE;
        assign lw_stall    = u_soc.core.hu.lwStall;
        assign div_busy    = u_soc.core.hu.BusyE;
        assign front_stall = u_soc.core.hu.frontStall;
        assign pc_e        = u_soc.core.dp.PCE;
        assign target_e    = u_soc.core.dp.PCTargetE;
        assign daddr_e     = u_soc.core.dp.DMemAddrE;
        assign dread_e     = u_soc.core.dp.DMemReadE;
        assign dwrite_e    = u_soc.core.dp.DMemWriteE;
        assign valid_e     = u_soc.core.dp.ValidE;

    end
    /* verilator lint_on PINCONNECTEMPTY */

    // The instruction in EX, if it's on the right path - and moving on, not
    // frozen by a data-cache stall.
    logic ex_valid, branch, taken, predicted, backward, jump, jump_reg, stall, div, ibubble;

    assign ex_valid  = ~redirect_m & ~dstall;
    assign branch    = ex_valid & branch_e;
    assign taken     = taken_e;
    assign predicted = pred_e;
    assign backward  = imm_msb_e;
    assign jump      = ex_valid & jump_e;
    assign jump_reg  = jumpreg_e;
    assign stall     = lw_stall & ~div_busy & ex_valid; // load-use, unless squashed
    assign div       = div_busy & ~dstall;
    assign ibubble   = istall & ~front_stall & ex_valid; // fetch held up by the cache alone

    assign bt_valid = branch | jump;
    assign bt_pc    = 64'(pc_e);
    assign bt_target = 64'(target_e);
    assign bt_taken = jump | (branch & taken);

    // an access in EX is taken by the memory in a cycle it doesn't stall
    assign dt_valid = (dread_e | dwrite_e) & ~dstall;
    assign dt_pc    = 64'(pc_e);
    assign dt_addr  = 64'(daddr_e);
    assign dt_load  = dread_e;

    // a multiply or divide leaves in its last cycle in EX
    assign it_valid    = valid_e & ex_valid & ~div_busy;
    assign it_pc       = 64'(pc_e);
    assign it_redirect = pcsrc_e;

    always_ff @(posedge clk) begin

        if (rst) begin
            cycles          <= '0;
            load_use_stalls <= '0;
            mul_use_stalls  <= '0;
            div_stalls      <= '0;
            mispredicts     <= '0;
            jal_count       <= '0;
            jalr_count      <= '0;
            br_fwd_taken    <= '0;
            br_fwd_not      <= '0;
            br_bwd_taken    <= '0;
            br_bwd_not      <= '0;
            redirects       <= '0;
            trap_redirects  <= '0;
            icache_bubbles      <= '0;
            dcache_load_stalls  <= '0;
            dcache_store_stalls <= '0;
            io_stalls           <= '0;
            icache_misses       <= '0;
            dcache_misses       <= '0;
            dcache_writebacks   <= '0;
        end else begin
            cycles <= cycles + 1;
            if (stall)                           load_use_stalls <= load_use_stalls + 1;
            if (stall && mul_e)                  mul_use_stalls  <= mul_use_stalls + 1;
            if (div)                             div_stalls      <= div_stalls + 1;
            if (branch && taken != predicted)    mispredicts     <= mispredicts + 1;
            if (jump && !jump_reg)               jal_count       <= jal_count + 1;
            if (jump && jump_reg && pcsrc_e)     jalr_count      <= jalr_count + 1;
            if (branch && !backward && taken)    br_fwd_taken    <= br_fwd_taken + 1;
            if (branch && !backward && !taken)   br_fwd_not      <= br_fwd_not + 1;
            if (branch && backward && taken)     br_bwd_taken    <= br_bwd_taken + 1;
            if (branch && backward && !taken)    br_bwd_not      <= br_bwd_not + 1;
            if (pcsrc_m && !dstall) redirects   <= redirects + 1;
            if (redirect_m && !pcsrc_m && !dstall) trap_redirects <= trap_redirects + 1;
            if (ibubble)                         icache_bubbles  <= icache_bubbles + 1;
            if (dstall && !dstall_store && !iostall) dcache_load_stalls <= dcache_load_stalls + 1;
            if (iostall)                         io_stalls       <= io_stalls + 1;
            if (dstall && dstall_store)          dcache_store_stalls <= dcache_store_stalls + 1;
            if (ifill)                           icache_misses   <= icache_misses + 1;
            if (dfill)                           dcache_misses   <= dcache_misses + 1;
            if (dwback)                          dcache_writebacks <= dcache_writebacks + 1;
        end

    end

endmodule
