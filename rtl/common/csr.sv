// The machine-mode CSRs, and the trap logic, for the instruction in MEM -
// where the core commits: everything older has retired, nothing younger
// has changed anything that lasts (a store in EX is still cancellable).
//
// The instruction in MEM either:
//
//   - traps, if it raised an exception on the way (illegal instruction,
//     ecall, ebreak, a misaligned access or jump target) or is a CSR access
//     this core doesn't allow (an unimplemented CSR, a write to a read-only
//     one). It doesn't commit: mepc gets its PC, and it's replaced by a
//     bubble on its way to WB;
//   - is followed by an interrupt, if one is pending and enabled: it
//     commits, then the trap is taken, mepc getting the PC it would have
//     gone on to. Not after a CSR access or mret, whose effects on the
//     interrupt enables the decision would miss - the next instruction
//     takes it;
//   - returns from a trap (mret), to mepc;
//   - or reads and writes its CSR, if it's a CSR instruction.
//
// Any of the first three redirects fetch (redirect, target), squashing
// everything younger, like a mispredict. Nothing changes while stall is
// high (the data memory has frozen the pipeline): the decision is made
// again, and acted on, in the cycle MEM moves on.
//
// CSRs (privileged spec 1.12, machine mode only):
//
//   mstatus    MIE, MPIE; MPP reads as M (no other mode)
//   mstatush   zero
//   misa       RV32IM, writes ignored
//   mie, mip   MSI, MTI, MEI; mip follows the interrupt inputs
//   mtvec      direct or vectored (interrupts to BASE + 4 x cause)
//   mscratch, mepc, mcause, mtval
//   mcycle, minstret (64-bit, and their h halves), and cycle, time,
//   instret, read-only, for user code (Zicntr); time is the SoC's mtime
//   mhpmcounter3-31, mhpmevent3-31: zero, writes ignored
//   mvendorid, marchid, mimpid, mhartid, mconfigptr: zero
//
// Any other CSR is illegal - PMP's included: with no PMP entries, as in
// Spike, its CSRs don't exist. mepc's two low bits are zero: there are no
// 16-bit instructions. mtval gets the address of a misaligned access or
// jump target, and zero for other exceptions.
module csr (

    input  logic        clk,
    input  logic        rst,
    input  logic        stall,

    // the instruction in MEM
    input  logic        valid,     // an instruction, not a bubble
    input  logic        csr,       // a CSR instruction...
    input  logic [11:0] addr,      //   its CSR
    input  logic [1:0]  op,        //   01 write, 10 set, 11 clear (funct3[1:0])
    input  logic        src_zero,  //   rs1 / zimm is 0: set and clear write nothing
    input  logic [31:0] operand,   //   rs1's value or zimm
    input  logic        exc,       // an exception raised on its way here...
    input  logic [3:0]  exc_cause, //   its cause
    input  logic [31:0] exc_tval,  //   and mtval
    input  logic        mret,
    input  logic [31:0] pc,        // its PC
    input  logic [31:0] next_pc,   // the PC it goes on to

    input  logic        irq_software,
    input  logic        irq_timer,
    input  logic        irq_external,
    input  logic [63:0] mtime,

    output logic [31:0] rdata,     // a CSR instruction's result
    output logic        redirect,
    output logic [31:0] target,
    output logic        trap,      // the instruction traps: it doesn't commit
    output logic        intr       // an interrupt is taken after it

`ifdef RISCV_FORMAL
    ,
    // Each CSR before and after the instruction in MEM, for RVFI
    output logic [31:0] rvfi_mstatus_r,  rvfi_mstatus_w,
    output logic [31:0] rvfi_mie_r,      rvfi_mie_w,
    output logic [31:0] rvfi_mtvec_r,    rvfi_mtvec_w,
    output logic [31:0] rvfi_mscratch_r, rvfi_mscratch_w,
    output logic [31:0] rvfi_mepc_r,     rvfi_mepc_w,
    output logic [31:0] rvfi_mcause_r,   rvfi_mcause_w,
    output logic [31:0] rvfi_mtval_r,    rvfi_mtval_w,
    output logic [31:0] rvfi_mip_r,      rvfi_mip_w,
    output logic [63:0] rvfi_mcycle_r,   rvfi_mcycle_w,
    output logic [63:0] rvfi_minstret_r, rvfi_minstret_w
`endif

);

    localparam logic [31:0] MISA = 32'h4000_1100; // MXL = 32, I, M

    // ---------------------------------------------------------------
    // State
    logic        mstatus_mie, mstatus_mpie;
    logic        mie_msie, mie_mtie, mie_meie;
    logic [29:0] mtvec_base;
    logic        mtvec_mode;
    logic [31:0] mscratch, mcause, mtval;
    logic [29:0] mepc;                 // bits 31:2
    logic [63:0] mcycle, minstret;

    logic [31:0] mstatus_v, mie_v, mip_v, mtvec_v, mepc_v;

    assign mstatus_v = {19'b0, 2'b11, 3'b0, mstatus_mpie, 3'b0, mstatus_mie, 3'b0};
    assign mie_v     = {20'b0, mie_meie, 3'b0, mie_mtie, 3'b0, mie_msie, 3'b0};
    assign mip_v     = {20'b0, irq_external, 3'b0, irq_timer, 3'b0, irq_software, 3'b0};
    assign mtvec_v   = {mtvec_base, 1'b0, mtvec_mode};
    assign mepc_v    = {mepc, 2'b00};

    // ---------------------------------------------------------------
    // Reads, and which CSRs exist
    logic exists;

    always_comb begin
        exists = 1'b1;
        rdata  = 32'b0;
        case (addr)
            12'h300: rdata = mstatus_v;
            12'h301: rdata = MISA;
            12'h304: rdata = mie_v;
            12'h305: rdata = mtvec_v;
            12'h310: rdata = 32'b0;            // mstatush
            12'h340: rdata = mscratch;
            12'h341: rdata = mepc_v;
            12'h342: rdata = mcause;
            12'h343: rdata = mtval;
            12'h344: rdata = mip_v;
            12'hB00, 12'hC00: rdata = mcycle[31:0];
            12'hB80, 12'hC80: rdata = mcycle[63:32];
            12'hB02, 12'hC02: rdata = minstret[31:0];
            12'hB82, 12'hC82: rdata = minstret[63:32];
            12'hC01: rdata = mtime[31:0];
            12'hC81: rdata = mtime[63:32];
            12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15: rdata = 32'b0; // IDs, mconfigptr
            default:
                // mhpmcounter3-31(h), mhpmevent3-31: zero
                exists = (addr[11:5] == 7'b1011000 || addr[11:5] == 7'b1011100 ||
                          addr[11:5] == 7'b0011001) && addr[4:0] >= 5'd3;
        endcase
    end

    // ---------------------------------------------------------------
    // The decision
    logic       writes, illegal, exc_all, do_mret, csr_write;
    logic [2:0] pending;
    logic [3:0] icause;
    logic [31:0] wval;

    assign writes    = csr && (op == 2'b01 || !src_zero);
    assign illegal   = csr && (!exists || (addr[11:10] == 2'b11 && writes));
    assign exc_all   = valid && (exc || illegal);
    assign pending   = {irq_external & mie_meie, irq_software & mie_msie, irq_timer & mie_mtie};
    assign intr      = valid && !exc_all && !csr && !mret && mstatus_mie && |pending;
    assign icause    = pending[2] ? 4'd11 : pending[1] ? 4'd3 : 4'd7; // MEI > MSI > MTI
    assign trap      = exc_all;
    assign do_mret   = valid && mret && !exc_all;
    assign csr_write = valid && writes && !illegal;

    assign redirect  = exc_all || intr || do_mret;
    assign target    = do_mret                ? mepc_v
                     : (intr && mtvec_mode)   ? {mtvec_base + 30'(icause), 2'b00}
                     :                          {mtvec_base, 2'b00};

    always_comb begin
        case (op)
            2'b01:   wval = operand;
            2'b10:   wval = rdata | operand;
            default: wval = rdata & ~operand;
        endcase
    end

    // ---------------------------------------------------------------
    // Next state: what the instruction in MEM leaves, written in the cycle
    // it moves on
    logic        mie_n, mpie_n, msie_n, mtie_n, meie_n, mtvec_mode_n;
    logic [29:0] mtvec_base_n, mepc_n;
    logic [31:0] mscratch_n, mcause_n, mtval_n;
    logic [63:0] mcycle_n, minstret_n;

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
            mepc_n   = exc_all ? pc[31:2] : next_pc[31:2];
            mcause_n = exc_all ? (exc ? {28'b0, exc_cause} : 32'd2) : {1'b1, 27'b0, icause};
            mtval_n  = exc_all && exc ? exc_tval : 32'b0;
            mpie_n   = mstatus_mie;
            mie_n    = 1'b0;
        end else if (do_mret) begin
            mie_n  = mstatus_mpie;
            mpie_n = 1'b1;
        end else if (csr_write) begin
            case (addr)
                12'h300: begin mie_n = wval[3]; mpie_n = wval[7]; end
                12'h304: begin msie_n = wval[3]; mtie_n = wval[7]; meie_n = wval[11]; end
                12'h305: begin mtvec_base_n = wval[31:2]; mtvec_mode_n = wval[0]; end
                12'h340: mscratch_n = wval;
                12'h341: mepc_n     = wval[31:2];
                12'h342: mcause_n   = wval;
                12'h343: mtval_n    = wval;
                12'hB00: mcycle_n   = {mcycle[63:32], wval};
                12'hB80: mcycle_n   = {wval, mcycle[31:0]};
                12'hB02: minstret_n = {minstret[63:32], wval};
                12'hB82: minstret_n = {wval, minstret[31:0]};
                default: ;
            endcase
        end
    end

    // A counter written by the instruction holds its new value; otherwise
    // mcycle counts every cycle and minstret every instruction that commits.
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
            mtvec_base   <= 30'b0;
            mtvec_mode   <= 1'b0;
            mcause       <= 32'b0;
            mcycle       <= 64'b0;
            minstret     <= 64'b0;

        end else begin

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
    // A CSR instruction's write is reported as the value it wrote, before
    // the CSR's read-only and WARL bits apply (riscv-formal's convention:
    // what the CSR then holds shows in the next read); any other change -
    // a trap's, mret's - as the CSR's new value.
    function automatic logic [31:0] rvfi_w(input logic [11:0] a, input logic [31:0] next);
        if (csr_write && addr == a) rvfi_w = wval;
        else                        rvfi_w = next;
    endfunction

    assign rvfi_mstatus_r  = mstatus_v;
    assign rvfi_mstatus_w  = rvfi_w(12'h300, {19'b0, 2'b11, 3'b0, mpie_n, 3'b0, mie_n, 3'b0});
    assign rvfi_mie_r      = mie_v;
    assign rvfi_mie_w      = rvfi_w(12'h304, {20'b0, meie_n, 3'b0, mtie_n, 3'b0, msie_n, 3'b0});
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
