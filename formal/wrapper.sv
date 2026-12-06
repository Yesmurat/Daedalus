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

    (* keep *) `rvformal_rand_reg [31:0] RD_instr;
    (* keep *) `rvformal_rand_reg [31:0] RD_data;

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

    /* verilator lint_off PINCONNECTEMPTY */
    riscv #(.RESET_VECTOR(32'h80000000)) uut (

        .clk            ( clock          ),
        .clr            ( reset          ),
        .RD_instr       ( RD_instr       ),
        .RD_data        ( RD_data        ),
        .IMemStall      ( IMemStall      ),
        .DMemStall      ( DMemStall      ),

        .IMemAddr       (                ),
        .DMemAddrE      (                ),
        .DMemReadE      (                ),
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
        .rvfi_mem_wdata ( rvfi_mem_wdata )

    );
    /* verilator lint_on PINCONNECTEMPTY */

    // No traps, interrupts or halting, and always machine mode, RV32.
    assign rvfi_trap = 1'b0;
    assign rvfi_halt = 1'b0;
    assign rvfi_intr = 1'b0;
    assign rvfi_mode = 2'd3;
    assign rvfi_ixl  = 2'd1;

    // What the core doesn't implement, ruled out.
    //
    // The spec makes these instructions trap; the core has no traps and
    // leaves them undefined (docs/architecture.md: misaligned accesses aren't supported),
    // so the checks can't hold for them. Assume software never does them:
    //
    // - a load or store to an address not aligned to its size, and
    // - a jump or branch to an address not a multiple of 4 (there's no C
    //   extension, so that's a misaligned fetch). For jal and branches that
    //   depends only on the immediate's bit 1, so those encodings are ruled
    //   out whether or not the branch is taken; for jalr, on rs1 + imm.
    //
    // Everything else, including any instruction the core doesn't
    // implement, is unconstrained.
    wire [31:0] insn   = rvfi_insn;
    wire [6:0]  opcode = insn[6:0];
    wire [2:0]  funct3 = insn[14:12];
    wire [31:0] imm_i  = {{20{insn[31]}}, insn[31:20]};
    wire [31:0] imm_s  = {{20{insn[31]}}, insn[31:25], insn[11:7]};

    wire [31:0] load_addr  = rvfi_rs1_rdata + imm_i;
    wire [31:0] store_addr = rvfi_rs1_rdata + imm_s;
    wire [31:0] jalr_addr  = rvfi_rs1_rdata + imm_i;

    function automatic misaligned(input [2:0] f3, input [31:0] addr);
        misaligned = (f3[1:0] == 2'b01) ? addr[0] :           // lh/lhu/sh
                     (f3[1:0] == 2'b10) ? (addr[1:0] != 0) :  // lw/sw
                     1'b0;                                    // bytes
    endfunction

    wire misaligned_mem = (opcode == 7'b0000011 && misaligned(funct3, load_addr)) ||
                          (opcode == 7'b0100011 && misaligned(funct3, store_addr));

    wire misaligned_target = (opcode == 7'b1101111 && insn[21]) ||    // jal: imm[1]
                             (opcode == 7'b1100011 && insn[8])  ||    // branch: imm[1]
                             (opcode == 7'b1100111 && jalr_addr[1]);  // jalr

    always @* if (!reset && rvfi_valid) assume (!misaligned_mem && !misaligned_target);

endmodule
