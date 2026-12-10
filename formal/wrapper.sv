// riscv-formal wrapper: the core (rtl/riscv.sv, built with RISCV_FORMAL so
// it has its RVFI trace port) as riscv-formal's checks see it.
//
// Both memories are left to the solver: every cycle the instruction and
// load-data buses can carry any value at all, so the checks cover every
// program and every memory content, not just consistent ones - the RVFI
// trace records what the core was actually given.
module rvfi_wrapper (

    input clock,
    input reset,
    `RVFI_OUTPUTS

);

    localparam XLEN = `RISCV_FORMAL_XLEN;

    (* keep *) `rvformal_rand_reg [31:0]     RD_instr;
    (* keep *) `rvformal_rand_reg [XLEN-1:0] RD_data;

    // Memory stalls. The main run (checks.cfg) has none: single-cycle
    // memories, the deepest proofs. The stall run (stalls.cfg) defines
    // DAEDALUS_MEM_STALLS: then either memory may stall on any cycle, at
    // most one cycle at a time each - longer bursts make the proofs
    // intractable; the random-stall simulation (make stall-test) covers
    // them.
`ifdef DAEDALUS_MEM_STALLS
    (* keep *) `rvformal_rand_reg IMemStall;
    (* keep *) `rvformal_rand_reg DMemStall;

    reg istall_q = 0, dstall_q = 0;
    always @(posedge clock) begin
        istall_q <= IMemStall;
        dstall_q <= DMemStall;
    end
    always @* begin
        assume (!(IMemStall && istall_q));
        assume (!(DMemStall && dstall_q));
    end

    // The liveness and hang checks get a fairer memory still: no two
    // stalled cycles in a row on either port. Their bounded depth has to fit
    // whole instructions through the pipeline; alternating the two stalls,
    // a memory can slow it until nothing retires within the depth - which
    // is slowness, not a deadlock.
`ifdef DAEDALUS_FAIR_MEMORY
    reg stall_q = 0;
    always @(posedge clock) stall_q <= IMemStall | DMemStall;
    always @* assume (!((IMemStall | DMemStall) && stall_q));
`endif
`else
    wire IMemStall = 1'b0;
    wire DMemStall = 1'b0;
`endif

    // Interrupts and the timer: anything, any cycle - the solver picks when
    // each interrupt line rises and falls.
    (* keep *) `rvformal_rand_reg        irq_software;
    (* keep *) `rvformal_rand_reg        irq_timer;
    (* keep *) `rvformal_rand_reg        irq_external;
    (* keep *) `rvformal_rand_reg [63:0] mtime;

    /* verilator lint_off PINCONNECTEMPTY */
    riscv #(.XLEN(XLEN), .RESET_VECTOR(32'h80000000)) uut (

        .clk            ( clock          ),
        .clr            ( reset          ),
        .RD_instr       ( RD_instr       ),
        .RD_data        ( RD_data        ),
        .IMemStall      ( IMemStall      ),
        .DMemStall      ( DMemStall      ),
        .irq_software   ( irq_software   ),
        .irq_timer      ( irq_timer      ),
        .irq_external   ( irq_external   ),
        .mtime          ( mtime          ),

        .IMemAddr       (                ),
        .DMemAddrE      (                ),
        .DMemReadE      (                ),
        .DMemFault      ( 1'b0           ),
        .DMemFenceIE    (                ),
        .DMemWriteE     (                ),
        .DMemWDataE     (                ),
        .DMemBEE        (                ),
        .PCF            (                ),
        .ALUResultM     (                ),
        .WriteDataM     (                ),
        .MemWriteM      (                ),
        .byteEnable     (                ),
        .RegWriteW      (                ),
        .RdW            (                ),
        .ResultW        (                ),
        .PCPlus4W       (                ),

        .rvfi_valid     ( rvfi_valid     ),
        .rvfi_order     ( rvfi_order     ),
        .rvfi_insn      ( rvfi_insn      ),
        .rvfi_rs1_addr  ( rvfi_rs1_addr  ),
        .rvfi_rs2_addr  ( rvfi_rs2_addr  ),
        .rvfi_rs1_rdata ( rvfi_rs1_rdata ),
        .rvfi_rs2_rdata ( rvfi_rs2_rdata ),
        .rvfi_rd_addr   ( rvfi_rd_addr   ),
        .rvfi_rd_wdata  ( rvfi_rd_wdata  ),
        .rvfi_pc_rdata  ( rvfi_pc_rdata  ),
        .rvfi_pc_wdata  ( rvfi_pc_wdata  ),
        .rvfi_mem_addr  ( rvfi_mem_addr  ),
        .rvfi_mem_rmask ( rvfi_mem_rmask ),
        .rvfi_mem_wmask ( rvfi_mem_wmask ),
        .rvfi_mem_rdata ( rvfi_mem_rdata ),
        .rvfi_mem_wdata ( rvfi_mem_wdata ),
        .rvfi_trap      ( rvfi_trap      ),
        .rvfi_intr      ( rvfi_intr      ),
        .rvfi_csr_mstatus_rmask ( rvfi_csr_mstatus_rmask ), .rvfi_csr_mstatus_wmask ( rvfi_csr_mstatus_wmask ),
        .rvfi_csr_mstatus_rdata ( rvfi_csr_mstatus_rdata ), .rvfi_csr_mstatus_wdata ( rvfi_csr_mstatus_wdata ),
        .rvfi_csr_mie_rmask ( rvfi_csr_mie_rmask ), .rvfi_csr_mie_wmask ( rvfi_csr_mie_wmask ),
        .rvfi_csr_mie_rdata ( rvfi_csr_mie_rdata ), .rvfi_csr_mie_wdata ( rvfi_csr_mie_wdata ),
        .rvfi_csr_mtvec_rmask ( rvfi_csr_mtvec_rmask ), .rvfi_csr_mtvec_wmask ( rvfi_csr_mtvec_wmask ),
        .rvfi_csr_mtvec_rdata ( rvfi_csr_mtvec_rdata ), .rvfi_csr_mtvec_wdata ( rvfi_csr_mtvec_wdata ),
        .rvfi_csr_mscratch_rmask ( rvfi_csr_mscratch_rmask ), .rvfi_csr_mscratch_wmask ( rvfi_csr_mscratch_wmask ),
        .rvfi_csr_mscratch_rdata ( rvfi_csr_mscratch_rdata ), .rvfi_csr_mscratch_wdata ( rvfi_csr_mscratch_wdata ),
        .rvfi_csr_mepc_rmask ( rvfi_csr_mepc_rmask ), .rvfi_csr_mepc_wmask ( rvfi_csr_mepc_wmask ),
        .rvfi_csr_mepc_rdata ( rvfi_csr_mepc_rdata ), .rvfi_csr_mepc_wdata ( rvfi_csr_mepc_wdata ),
        .rvfi_csr_mcause_rmask ( rvfi_csr_mcause_rmask ), .rvfi_csr_mcause_wmask ( rvfi_csr_mcause_wmask ),
        .rvfi_csr_mcause_rdata ( rvfi_csr_mcause_rdata ), .rvfi_csr_mcause_wdata ( rvfi_csr_mcause_wdata ),
        .rvfi_csr_mtval_rmask ( rvfi_csr_mtval_rmask ), .rvfi_csr_mtval_wmask ( rvfi_csr_mtval_wmask ),
        .rvfi_csr_mtval_rdata ( rvfi_csr_mtval_rdata ), .rvfi_csr_mtval_wdata ( rvfi_csr_mtval_wdata ),
        .rvfi_csr_mip_rmask ( rvfi_csr_mip_rmask ), .rvfi_csr_mip_wmask ( rvfi_csr_mip_wmask ),
        .rvfi_csr_mip_rdata ( rvfi_csr_mip_rdata ), .rvfi_csr_mip_wdata ( rvfi_csr_mip_wdata ),
        .rvfi_csr_mcycle_rmask ( rvfi_csr_mcycle_rmask ), .rvfi_csr_mcycle_wmask ( rvfi_csr_mcycle_wmask ),
        .rvfi_csr_mcycle_rdata ( rvfi_csr_mcycle_rdata ), .rvfi_csr_mcycle_wdata ( rvfi_csr_mcycle_wdata ),
        .rvfi_csr_minstret_rmask ( rvfi_csr_minstret_rmask ), .rvfi_csr_minstret_wmask ( rvfi_csr_minstret_wmask ),
        .rvfi_csr_minstret_rdata ( rvfi_csr_minstret_rdata ), .rvfi_csr_minstret_wdata ( rvfi_csr_minstret_wdata )

    );
    /* verilator lint_on PINCONNECTEMPTY */

    // No halting; always machine mode, at the core's XLEN.
    assign rvfi_halt = 1'b0;
    assign rvfi_mode = 2'd3;
    assign rvfi_ixl  = XLEN == 64 ? 2'd2 : 2'd1;

    // The constant CSRs (rtl/common/csr.sv), as the core reads them. misa
    // and mstatush can be written (and ignore it): a write is reported as
    // the value written, as the core reports its other CSRs'.
    wire        csr_insn  = rvfi_insn[6:0] == 7'b1110011 && rvfi_insn[13:12] != 2'b00;
    wire        csr_wr    = csr_insn && (rvfi_insn[13:12] == 2'b01 || rvfi_insn[19:15] != 5'd0);
    wire [XLEN-1:0] csr_arg = rvfi_insn[14] ? rvfi_insn[19:15] : rvfi_rs1_rdata;

    function automatic [XLEN-1:0] csr_written(input [XLEN-1:0] old);
        case (rvfi_insn[13:12])
            2'b01:   csr_written = csr_arg;
            2'b10:   csr_written = old | csr_arg;
            default: csr_written = old & ~csr_arg;
        endcase
    endfunction

    // MXL (the top two bits) 1 or 2; I and M
    localparam [XLEN-1:0] MISA = (XLEN == 64 ? 64'h8000_0000_0000_0000 : 64'h4000_0000) | 64'h1100;

    assign rvfi_csr_misa_rmask = '1;
    assign rvfi_csr_misa_wmask = '1;
    assign rvfi_csr_misa_rdata = MISA;
    assign rvfi_csr_misa_wdata = (csr_wr && rvfi_insn[31:20] == 12'h301) ? csr_written(MISA) : MISA;
`ifdef RISCV_FORMAL_CSR_MSTATUSH
    assign rvfi_csr_mstatush_rmask = '1;
    assign rvfi_csr_mstatush_wmask = '1;
    assign rvfi_csr_mstatush_rdata = {XLEN{1'b0}};
    assign rvfi_csr_mstatush_wdata = (csr_wr && rvfi_insn[31:20] == 12'h310) ? csr_written({XLEN{1'b0}}) : {XLEN{1'b0}};
`endif
    assign rvfi_csr_mvendorid_rmask = '1;
    assign rvfi_csr_mvendorid_wmask = '1;
    assign rvfi_csr_mvendorid_rdata = {XLEN{1'b0}};
    assign rvfi_csr_mvendorid_wdata = {XLEN{1'b0}};
    assign rvfi_csr_marchid_rmask = '1;
    assign rvfi_csr_marchid_wmask = '1;
    assign rvfi_csr_marchid_rdata = {XLEN{1'b0}};
    assign rvfi_csr_marchid_wdata = {XLEN{1'b0}};
    assign rvfi_csr_mimpid_rmask = '1;
    assign rvfi_csr_mimpid_wmask = '1;
    assign rvfi_csr_mimpid_rdata = {XLEN{1'b0}};
    assign rvfi_csr_mimpid_wdata = {XLEN{1'b0}};
    assign rvfi_csr_mhartid_rmask = '1;
    assign rvfi_csr_mhartid_wmask = '1;
    assign rvfi_csr_mhartid_rdata = {XLEN{1'b0}};
    assign rvfi_csr_mhartid_wdata = {XLEN{1'b0}};
    assign rvfi_csr_mconfigptr_rmask = '1;
    assign rvfi_csr_mconfigptr_wmask = '1;
    assign rvfi_csr_mconfigptr_rdata = {XLEN{1'b0}};
    assign rvfi_csr_mconfigptr_wdata = {XLEN{1'b0}};

endmodule
