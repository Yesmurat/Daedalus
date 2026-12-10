/*
Branch prediction at fetch: jal is taken, jalr isn't predicted, and a
branch is taken if backward, not if forward, unless its 2-bit counter
disagrees. Counters are read a cycle ahead (fetch_addr) and written a
cycle after EX resolves the branch.
*/
module branch_predict #(

    parameter int XLEN    = 32,
    parameter int ENTRIES = 128 // counters; a power of two

) (

    input  logic            clk,

    // Fetch
    input  logic [XLEN-1:0] fetch_addr,      // the PC fetch moves to next cycle
    input  logic [31:0]     instr,           // the instruction at pc
    input  logic [XLEN-1:0] pc,
    output logic            taken,           // predicted taken: fetch target next
    output logic [XLEN-1:0] target,
    output logic [1:0]      counter,         // this branch's counter, for the update

    // Update, from a conditional branch resolved in EX
    input  logic            update,          // a branch on the right path is in EX
    input  logic [XLEN-1:0] update_pc,
    input  logic            update_backward, // its offset is negative
    input  logic            update_taken,    // its outcome
    input  logic [1:0]      update_counter   // its counter as read at fetch

);

    localparam int IW = $clog2(ENTRIES);

    logic            is_branch, is_jal;
    logic [XLEN-1:0] imm_b, imm_j, target_b, target_j;

    assign is_branch = (instr[6:0] == 7'b1100011);
    assign is_jal    = (instr[6:0] == 7'b1101111);

    // B-type and J-type immediates; a negative one means a backward branch.
    assign imm_b = {{(XLEN-12){instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};
    assign imm_j = {{(XLEN-20){instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0};

    // Both targets are added at once and the decode picks one at the end, off
    // fetch's longest path (instruction in, next fetch address out)
    assign target_b = pc + imm_b;
    assign target_j = pc + imm_j;

    // The counter table
    logic [1:0] table_mem [ENTRIES];

    // Zero in simulation only; synthesis and formal leave it arbitrary, as
    // what the table predicts must never change what the core computes
`ifndef RISCV_FORMAL
    initial
        for (int i = 0; i < ENTRIES; i++) table_mem[i] = 2'b00;
`endif

    always_ff @(posedge clk) counter <= table_mem[fetch_addr[IW+1:2]];

    assign taken  = is_jal | (is_branch & (instr[31] ^ counter[1]));
    assign target = is_jal ? target_j : target_b;

    // Count towards "disagree" when the outcome went against the static rule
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
