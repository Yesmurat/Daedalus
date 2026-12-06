// Benchmark top: the SoC (soc/soc.sv), or with CACHED the SoC with caches
// (cache/cached_soc.sv), plus counters that break the run's clock cycles
// down by where they go, read by bench/sim_main.cpp. Simulation only.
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
//
// With caches, a data-cache stall freezes the whole pipeline: those cycles
// are counted as such and nothing else is (the instruction in EX is held,
// not repeated). An instruction-cache stall sends a bubble into decode
// each cycle it lasts, unless the pipeline is held up anyway.
module bench_top #(

    parameter int CLK_HZ     = 16_875_000,
    parameter int BAUD       = 115_200,
    parameter int IMEM_DEPTH = 8192,
    parameter int DMEM_DEPTH = 4096,
    parameter     IMEM_INIT  = "",
    parameter     DMEM_INIT  = "",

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
    output logic [63:0] div_stalls,      // cycles a divide held EX
    output logic [63:0] mispredicts,     // conditional branches predicted wrong
    output logic [63:0] jal_count,       // jal
    output logic [63:0] jalr_count,      // jalr
    output logic [63:0] br_fwd_taken,    // conditional branches, by direction
    output logic [63:0] br_fwd_not,      //   (forward / backward) and outcome
    output logic [63:0] br_bwd_taken,
    output logic [63:0] br_bwd_not,
    output logic [63:0] redirects,       // cycles with PCSrcM: should equal the
                                         //   mispredicts plus jalr
    output logic [63:0] icache_bubbles,  // cycles an instruction-cache miss held fetch
    output logic [63:0] dcache_load_stalls,  // cycles frozen on data-cache misses
    output logic [63:0] dcache_store_stalls, //   and on a full write buffer (write-through)
    output logic [63:0] icache_misses,   // line fills
    output logic [63:0] dcache_misses,
    output logic [63:0] dcache_writebacks // dirty lines written back (write-back)
);

    // The memory system's events (none without caches)
    logic istall, dstall, dstall_store, ifill, dfill, dwback;

    /* verilator lint_off PINCONNECTEMPTY */
    if (CACHED) begin : sys

        cached_soc #(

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
            .IMEM_DEPTH   ( IMEM_DEPTH   ),
            .DMEM_DEPTH   ( DMEM_DEPTH   ),
            .IMEM_INIT    ( IMEM_INIT    ),
            .DMEM_INIT    ( DMEM_INIT    )

        ) u_soc (

            .clk       ( clk       ),
            .rst       ( rst       ),
            .leds      (           ),
            .uart_tx_o ( uart_tx_o )

        );

        assign istall       = u_soc.IMemStall;
        assign dstall       = u_soc.DMemStall;
        assign dstall_store = u_soc.mem.dc.full_stall;
        assign ifill        = u_soc.mem.arb.i_req_valid && u_soc.mem.arb.i_req_ready;
        assign dfill        = u_soc.mem.arb.d_req_valid && u_soc.mem.arb.d_req_ready && !u_soc.mem.arb.d_req_write;
        assign dwback       = u_soc.mem.arb.d_req_valid && u_soc.mem.arb.d_req_ready && u_soc.mem.arb.d_req_line;

    end else begin : sys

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

        assign istall       = 1'b0;
        assign dstall       = 1'b0;
        assign dstall_store = 1'b0;
        assign ifill        = 1'b0;
        assign dfill        = 1'b0;
        assign dwback       = 1'b0;

    end
    /* verilator lint_on PINCONNECTEMPTY */

    // The instruction in EX, if it's on the right path - and moving on, not
    // frozen by a data-cache stall.
    logic ex_valid, branch, taken, predicted, backward, jump, jump_reg, stall, div, ibubble;

    assign ex_valid = ~sys.u_soc.core.dp.PCSrcM & ~dstall;
    assign branch   = ex_valid & sys.u_soc.core.dp.BranchE;
    assign taken     = sys.u_soc.core.dp.branchTakenE;
    assign predicted = sys.u_soc.core.dp.predTakenE;
    assign backward = sys.u_soc.core.dp.ImmExtE[31];
    assign jump     = ex_valid & sys.u_soc.core.dp.JumpE;
    assign jump_reg = sys.u_soc.core.dp.jumpRegE;
    assign stall    = sys.u_soc.core.hu.lwStall & ~sys.u_soc.core.hu.DivBusyE & ex_valid; // load-use, unless squashed
    assign div      = sys.u_soc.core.hu.DivBusyE & ~dstall;
    assign ibubble  = istall & ~sys.u_soc.core.hu.frontStall & ex_valid; // fetch held up by the cache alone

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
            icache_bubbles      <= '0;
            dcache_load_stalls  <= '0;
            dcache_store_stalls <= '0;
            icache_misses       <= '0;
            dcache_misses       <= '0;
            dcache_writebacks   <= '0;
        end else begin
            cycles <= cycles + 1;
            if (stall)                           load_use_stalls <= load_use_stalls + 1;
            if (div)                             div_stalls      <= div_stalls + 1;
            if (branch && taken != predicted)    mispredicts     <= mispredicts + 1;
            if (jump && !jump_reg)               jal_count       <= jal_count + 1;
            if (jump && jump_reg)                jalr_count      <= jalr_count + 1;
            if (branch && !backward && taken)    br_fwd_taken    <= br_fwd_taken + 1;
            if (branch && !backward && !taken)   br_fwd_not      <= br_fwd_not + 1;
            if (branch && backward && taken)     br_bwd_taken    <= br_bwd_taken + 1;
            if (branch && backward && !taken)    br_bwd_not      <= br_bwd_not + 1;
            if (sys.u_soc.core.dp.PCSrcM && !dstall) redirects   <= redirects + 1;
            if (ibubble)                         icache_bubbles  <= icache_bubbles + 1;
            if (dstall && !dstall_store)         dcache_load_stalls  <= dcache_load_stalls + 1;
            if (dstall && dstall_store)          dcache_store_stalls <= dcache_store_stalls + 1;
            if (ifill)                           icache_misses   <= icache_misses + 1;
            if (dfill)                           dcache_misses   <= dcache_misses + 1;
            if (dwback)                          dcache_writebacks <= dcache_writebacks + 1;
        end

    end

endmodule
