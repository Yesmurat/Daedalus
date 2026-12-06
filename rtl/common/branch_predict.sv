// Branch prediction at fetch.
//
// Decodes the instruction coming out of the instruction memory in IF and
// predicts whether it's taken. A predicted-taken instruction redirects
// fetch to its target straight away, so when the prediction is right it
// costs no cycles. EX checks the prediction (it travels with the
// instruction), and a wrong one is redirected from MEM.
//
// - jal: always taken, and its target is PC + imm, so always right.
// - jalr: not predicted - its target is in a register - so it's
//   redirected from MEM.
// - Conditional branches: a static rule - backward taken (most likely a
//   loop), forward not - corrected per branch by a table of 2-bit
//   saturating counters, indexed by the branch's address. A counter tracks
//   whether its branch disagrees with the rule: predict the opposite once
//   it's 2 or more. The table starts at zero, so cold branches follow the
//   rule.
//
// The table is synchronous-read RAM, read with the address fetch
// will be at next cycle (fetch_addr, as for the instruction memory), so the
// counter arrives with the instruction. The counter read travels with the
// branch to EX, which hands it back with the outcome (update_*); the write
// lands a cycle later, from registers, keeping EX's late branch compare off
// the RAM's inputs. Two copies of a branch in flight at once (a tight loop)
// update from the same old value, losing a step - harmless for a predictor.
module branch_predict #(

    parameter int ENTRIES = 128 // counters; a power of two

) (

    input  logic        clk,

    // Fetch
    input  logic [31:0] fetch_addr,      // the PC fetch moves to next cycle
    input  logic [31:0] instr,           // the instruction at pc
    input  logic [31:0] pc,
    output logic        taken,           // predicted taken: fetch target next
    output logic [31:0] target,
    output logic [1:0]  counter,         // this branch's counter, for the update

    // Update, from a conditional branch resolved in EX
    input  logic        update,          // a branch on the right path is in EX
    input  logic [31:0] update_pc,
    input  logic        update_backward, // its offset is negative
    input  logic        update_taken,    // its outcome
    input  logic [1:0]  update_counter   // its counter as read at fetch

);

    localparam int IW = $clog2(ENTRIES);

    logic        is_branch, is_jal;
    logic [31:0] imm_b, imm_j, target_b, target_j;

    assign is_branch = (instr[6:0] == 7'b1100011);
    assign is_jal    = (instr[6:0] == 7'b1101111);

    // B-type and J-type immediates; a negative one means a backward branch.
    assign imm_b = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};
    assign imm_j = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0};

    // Both targets are added at once, straight from the instruction's bits,
    // and the decode only picks one at the end. Decoding first would put it
    // ahead of the adder, on fetch's longest path: instruction in, next fetch
    // address out, within one cycle.
    assign target_b = pc + imm_b;
    assign target_j = pc + imm_j;

    // The counter table
    logic [1:0] table_mem [ENTRIES];

    // Zero at the start of simulation. Synthesis drops it - flip-flops have
    // no power-up value - and formal verification (riscv-formal) leaves it
    // out, so the table starts with arbitrary contents there: what it
    // predicts must never affect what the core computes. A reset leaves the
    // table as it was, too.
`ifndef RISCV_FORMAL
    initial
        for (int i = 0; i < ENTRIES; i++) table_mem[i] = 2'b00;
`endif

    always_ff @(posedge clk) counter <= table_mem[fetch_addr[IW+1:2]];

    assign taken  = is_jal | (is_branch & (instr[31] ^ counter[1]));
    assign target = is_jal ? target_j : target_b;

    // Update: count towards "disagree" when the outcome went against the
    // static rule, towards "agree" when it didn't.
    logic          disagree;
    logic [1:0]    next_counter;
    logic          we_q;
    logic [IW-1:0] waddr_q;
    logic [1:0]    wdata_q;

    assign disagree = (update_taken != update_backward);

    always_comb begin
        if (disagree) next_counter = (update_counter == 2'b11) ? 2'b11 : update_counter + 2'b01;
        else          next_counter = (update_counter == 2'b00) ? 2'b00 : update_counter - 2'b01;
    end

    always_ff @(posedge clk) begin

        we_q    <= update;
        waddr_q <= update_pc[IW+1:2];
        wdata_q <= next_counter;

        if (we_q) table_mem[waddr_q] <= wdata_q;

    end

endmodule // Branch prediction
