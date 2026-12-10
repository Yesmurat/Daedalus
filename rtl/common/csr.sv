/*
Machine-mode CSRs and trap logic, for the instruction in MEM (the commit
point). It traps on an exception or a disallowed CSR access (mepc = its
PC; it becomes a bubble), lets a pending interrupt in after it (mepc = the
next PC; not after a CSR access or mret), returns (mret), or does its CSR
access. Traps and mret redirect fetch, and so does fence.i, to the next PC:
what was fetched behind it is fetched again. Nothing changes while stall
is high.

	mstatus   MIE, MPIE; MPP reads M     mie, mip  MSI, MTI, MEI
	mtvec     direct or vectored         misa      RV32IM or RV64IM, read-only
	mscratch, mepc (low bits zero), mcause, mtval (bad address or target)
	mcycle, minstret (64-bit); cycle, time (= mtime), instret read-only
	zero: mstatush, mhpmcounter/mhpmevent3-31, mvendorid ... mconfigptr
	RV32 only: mstatush and the counters' upper halves (mcycleh ...)
	any other CSR, PMP's included, is illegal
*/
module csr #(parameter int XLEN = 32) (

    input  logic            clk,
    input  logic            rst,
    input  logic            stall,

    // the instruction in MEM
    input  logic            valid,     //   an instruction, not a bubble
    input  logic            csr,       //   a CSR instruction...
    input  logic [11:0]     addr,      // 	its CSR
    input  logic [1:0]      op,        // 	01 write, 10 set, 11 clear (funct3[1:0])
    input  logic            src_zero,  // 	rs1 / zimm is 0: set and clear write nothing
    input  logic [XLEN-1:0] operand,   // 	rs1's value or zimm
    input  logic            exc,       //   an exception raised on its way here...
    input  logic [3:0]      exc_cause, // 	its cause
    input  logic [XLEN-1:0] exc_tval,  // 	and mtval
    input  logic            mret,
    input  logic            fencei,
    input  logic [XLEN-1:0] pc,        //   its PC
    input  logic [XLEN-1:0] next_pc,   //   the PC it goes on to

    input  logic            irq_software,
    input  logic            irq_timer,
    input  logic            irq_external,
    input  logic [63:0]     mtime,

    output logic [XLEN-1:0] rdata,     // a CSR instruction's result
    output logic            redirect,
    output logic [XLEN-1:0] target,
    output logic            trap,      // the instruction traps: it doesn't commit
    output logic            intr       // an interrupt is taken after it

`ifdef RISCV_FORMAL
    ,
    // Each CSR before and after the instruction in MEM, for RVFI
    output logic [XLEN-1:0] rvfi_mstatus_r,  rvfi_mstatus_w,
    output logic [XLEN-1:0] rvfi_mie_r,      rvfi_mie_w,
    output logic [XLEN-1:0] rvfi_mtvec_r,    rvfi_mtvec_w,
    output logic [XLEN-1:0] rvfi_mscratch_r, rvfi_mscratch_w,
    output logic [XLEN-1:0] rvfi_mepc_r,     rvfi_mepc_w,
    output logic [XLEN-1:0] rvfi_mcause_r,   rvfi_mcause_w,
    output logic [XLEN-1:0] rvfi_mtval_r,    rvfi_mtval_w,
    output logic [XLEN-1:0] rvfi_mip_r,      rvfi_mip_w,
    output logic [63:0]     rvfi_mcycle_r,   rvfi_mcycle_w,
    output logic [63:0]     rvfi_minstret_r, rvfi_minstret_w
`endif

);

    localparam bit RV32 = XLEN == 32;

    // MXL (the top two bits): 1 for 32, 2 for 64; extensions I and M
    localparam logic [XLEN-1:0] MISA = (XLEN'(RV32 ? 1 : 2) << (XLEN - 2)) | XLEN'(13'h1100);

    // ---------------------------------------------------------------
    // State
    logic            mstatus_mie, mstatus_mpie;
    logic            mie_msie, mie_mtie, mie_meie;
    logic [XLEN-3:0] mtvec_base;
    logic            mtvec_mode;
    logic [XLEN-1:0] mscratch, mcause, mtval;
    logic [XLEN-3:0] mepc;             // the PC but its low bits
    logic [63:0]     mcycle, minstret;

    logic [XLEN-1:0] mstatus_v, mie_v, mip_v, mtvec_v, mepc_v;

    assign mstatus_v = XLEN'({2'b11, 3'b0, mstatus_mpie, 3'b0, mstatus_mie, 3'b0});
    assign mie_v     = XLEN'({mie_meie, 3'b0, mie_mtie, 3'b0, mie_msie, 3'b0});
    assign mip_v     = XLEN'({irq_external, 3'b0, irq_timer, 3'b0, irq_software, 3'b0});
    assign mtvec_v   = {mtvec_base, 1'b0, mtvec_mode};
    assign mepc_v    = {mepc, 2'b00};

    // ---------------------------------------------------------------
    // Reads, and which CSRs exist
    logic exists;

    always_comb begin
        exists = 1'b1;
        rdata  = '0;
        case (addr)
            12'h300: rdata = mstatus_v;
            12'h301: rdata = MISA;
            12'h304: rdata = mie_v;
            12'h305: rdata = mtvec_v;
            12'h310: exists = RV32;            // mstatush
            12'h340: rdata = mscratch;
            12'h341: rdata = mepc_v;
            12'h342: rdata = mcause;
            12'h343: rdata = mtval;
            12'h344: rdata = mip_v;
            12'hB00, 12'hC00: rdata = mcycle[XLEN-1:0];
            12'hB80, 12'hC80: begin rdata = XLEN'(mcycle[63:32]);   exists = RV32; end
            12'hB02, 12'hC02: rdata = minstret[XLEN-1:0];
            12'hB82, 12'hC82: begin rdata = XLEN'(minstret[63:32]); exists = RV32; end
            12'hC01: rdata = mtime[XLEN-1:0];
            12'hC81: begin rdata = XLEN'(mtime[63:32]); exists = RV32; end
            12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15: rdata = '0; // IDs, mconfigptr
            default:
                // mhpmcounter3-31(h), mhpmevent3-31: zero
                exists = (addr[11:5] == 7'b1011000 || (RV32 && addr[11:5] == 7'b1011100) ||
                          addr[11:5] == 7'b0011001) && addr[4:0] >= 5'd3;
        endcase
    end

    // ---------------------------------------------------------------
    // The decision
    logic            writes, illegal, exc_all, do_mret, do_fencei, csr_write;
    logic [2:0]      pending;
    logic [3:0]      icause;
    logic [XLEN-1:0] wval;

    assign writes    = csr && (op == 2'b01 || !src_zero);
    assign illegal   = csr && (!exists || (addr[11:10] == 2'b11 && writes));
    assign exc_all   = valid && (exc || illegal);
    assign pending   = {irq_external & mie_meie, irq_software & mie_msie, irq_timer & mie_mtie};
    assign intr      = valid && !exc_all && !csr && !mret && mstatus_mie && |pending;
    assign icause    = pending[2] ? 4'd11 : pending[1] ? 4'd3 : 4'd7; // MEI > MSI > MTI
    assign trap      = exc_all;
    assign do_mret   = valid && mret && !exc_all;
    assign do_fencei = valid && fencei && !intr;
    assign csr_write = valid && writes && !illegal;

    assign redirect  = exc_all || intr || do_mret || do_fencei;
    assign target    = do_mret                ? mepc_v
                     : do_fencei              ? next_pc
                     : (intr && mtvec_mode)   ? {mtvec_base + (XLEN-2)'(icause), 2'b00}
                     :                          {mtvec_base, 2'b00};

    always_comb begin
        case (op)
            2'b01:   wval = operand;
            2'b10:   wval = rdata | operand;
            default: wval = rdata & ~operand;
        endcase
    end

    // ---------------------------------------------------------------
    // Next state, written in the cycle MEM moves on
    logic            mie_n, mpie_n, msie_n, mtie_n, meie_n, mtvec_mode_n;
    logic [XLEN-3:0] mtvec_base_n, mepc_n;
    logic [XLEN-1:0] mscratch_n, mcause_n, mtval_n;
    logic [63:0]     mcycle_n, minstret_n;

    always_comb begin
        mie_n        = mstatus_mie;
        mpie_n       = mstatus_mpie;
        msie_n       = mie_msie;
        mtie_n       = mie_mtie;
        meie_n       = mie_meie;
        mtvec_base_n = mtvec_base;
        mtvec_mode_n = mtvec_mode;
        mscratch_n   = mscratch;
        mepc_n       = mepc;
        mcause_n     = mcause;
        mtval_n      = mtval;
        mcycle_n     = mcycle;   // counted between instructions, below
        minstret_n   = minstret;

        if (exc_all || intr) begin
            mepc_n   = exc_all ? pc[XLEN-1:2] : next_pc[XLEN-1:2];
            mcause_n = exc_all ? (exc ? XLEN'(exc_cause) : XLEN'(2)) : {1'b1, (XLEN-1)'(icause)};
            mtval_n  = exc_all && exc ? exc_tval : '0;
            mpie_n   = mstatus_mie;
            mie_n    = 1'b0;
        end

        else if (do_mret) begin
            mie_n  = mstatus_mpie;
            mpie_n = 1'b1;
        end

        else if (csr_write) begin
            case (addr)
                12'h300: begin mie_n = wval[3]; mpie_n = wval[7]; end
                12'h304: begin msie_n = wval[3]; mtie_n = wval[7]; meie_n = wval[11]; end
                12'h305: begin mtvec_base_n = wval[XLEN-1:2]; mtvec_mode_n = wval[0]; end
                12'h340: mscratch_n = wval;
                12'h341: mepc_n     = wval[XLEN-1:2];
                12'h342: mcause_n   = wval;
                12'h343: mtval_n    = wval;
                12'hB00: mcycle_n[XLEN-1:0]   = wval; // RV32: the low half
                12'hB80: mcycle_n[63:32]      = wval[31:0];
                12'hB02: minstret_n[XLEN-1:0] = wval;
                12'hB82: minstret_n[63:32]    = wval[31:0];
                default: ;
            endcase
        end
    end

    // A counter write wins; else mcycle counts cycles, minstret commits
    logic cycle_written, instret_written;

    assign cycle_written   = csr_write && (addr == 12'hB00 || addr == 12'hB80);
    assign instret_written = csr_write && (addr == 12'hB02 || addr == 12'hB82);

    always_ff @(posedge clk) begin

        if (rst) begin

            mstatus_mie  <= 1'b0;
            mstatus_mpie <= 1'b0;
            mie_msie     <= 1'b0;
            mie_mtie     <= 1'b0;
            mie_meie     <= 1'b0;
            mtvec_base   <= '0;
            mtvec_mode   <= 1'b0;
            mcause       <= '0;
            mcycle       <= 64'b0;
            minstret     <= 64'b0;

        end

        else begin

            if (!stall) begin
                mstatus_mie  <= mie_n;
                mstatus_mpie <= mpie_n;
                mie_msie     <= msie_n;
                mie_mtie     <= mtie_n;
                mie_meie     <= meie_n;
                mtvec_base   <= mtvec_base_n;
                mtvec_mode   <= mtvec_mode_n;
                mscratch     <= mscratch_n;
                mepc         <= mepc_n;
                mcause       <= mcause_n;
                mtval        <= mtval_n;
            end

            mcycle <= (!stall && cycle_written) ? mcycle_n : mcycle + 64'd1;

            if (!stall && instret_written)               minstret <= minstret_n;
            else if (!stall && valid && !exc_all)        minstret <= minstret + 64'd1;

        end

    end

`ifdef RISCV_FORMAL
    // A CSR instruction's write is reported raw, before read-only and WARL
    // bits apply (riscv-formal's convention); a trap's or mret's, as stored.
    function automatic logic [XLEN-1:0] rvfi_w(input logic [11:0] a, input logic [XLEN-1:0] next);
        if (csr_write && addr == a) rvfi_w = wval;
        else                        rvfi_w = next;
    endfunction

    assign rvfi_mstatus_r  = mstatus_v;
    assign rvfi_mstatus_w  = rvfi_w(12'h300, XLEN'({2'b11, 3'b0, mpie_n, 3'b0, mie_n, 3'b0}));
    assign rvfi_mie_r      = mie_v;
    assign rvfi_mie_w      = rvfi_w(12'h304, XLEN'({meie_n, 3'b0, mtie_n, 3'b0, msie_n, 3'b0}));
    assign rvfi_mtvec_r    = mtvec_v;
    assign rvfi_mtvec_w    = rvfi_w(12'h305, {mtvec_base_n, 1'b0, mtvec_mode_n});
    assign rvfi_mscratch_r = mscratch;
    assign rvfi_mscratch_w = rvfi_w(12'h340, mscratch_n);
    assign rvfi_mepc_r     = mepc_v;
    assign rvfi_mepc_w     = rvfi_w(12'h341, {mepc_n, 2'b00});
    assign rvfi_mcause_r   = mcause;
    assign rvfi_mcause_w   = rvfi_w(12'h342, mcause_n);
    assign rvfi_mtval_r    = mtval;
    assign rvfi_mtval_w    = rvfi_w(12'h343, mtval_n);
    assign rvfi_mip_r      = mip_v;
    assign rvfi_mip_w      = rvfi_w(12'h344, mip_v);
    assign rvfi_mcycle_r   = mcycle;
    assign rvfi_mcycle_w   = cycle_written ? mcycle_n : mcycle;
    assign rvfi_minstret_r = minstret;
    assign rvfi_minstret_w = instret_written ? minstret_n : minstret;
`endif

endmodule // csr
