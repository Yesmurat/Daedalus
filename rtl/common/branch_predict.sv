/*
Branch prediction at fetch: jal is taken; a branch is taken if backward, not
if forward, unless its 2-bit counter disagrees (counters read a cycle ahead,
fetch_addr, and written a cycle after EX resolves the branch); a return is
predicted from the return-address stack. Other jalr aren't predicted.

The stack follows the spec's hints - a call writes a link register (x1, x5),
a return jumps through one - as instructions leave fetch. Each carries the
stack pointer it leaves behind, restored when it redirects fetch, which
undoes what the wrong path pushed and popped (its pointer, not entries it
overwrote). What the stack holds never changes results: EX checks the target.
*/
module branch_predict #(

    parameter int        XLEN         = 64,
    parameter int        ENTRIES      = 128,     // counters; a power of two
    parameter int        RAS_DEPTH    = 4,       // a power of two, at least 2
    parameter [XLEN-1:0] RESET_VECTOR = '0       // the stack's contents at reset

) (

    input  logic                         clk,
    input  logic                         rst,

    // Fetch
    input  logic [XLEN-1:0]              fetch_addr, // the PC fetch moves to next cycle
    input  logic [31:0]                  instr,      // the instruction at pc
    input  logic [XLEN-1:0]              pc,
    output logic                         taken,      // predicted taken: fetch target next
    output logic [XLEN-1:0]              target,
    output logic [1:0]                   counter,    // this branch's counter, for the update

    // The return-address stack
    input  logic                         advance,     // the instruction at pc goes on to ID
    input  logic [XLEN-1:0]              pc_plus4,    // what a call there pushes
    output logic [$clog2(RAS_DEPTH)-1:0] ras_ptr,     // the pointer after it
    input  logic                         restore,     // a redirect from MEM:
    input  logic [$clog2(RAS_DEPTH)-1:0] restore_ptr, // back to its pointer

    // Update, from a conditional branch resolved in EX
    input  logic                         update,          // a branch on the right path is in EX
    input  logic [XLEN-1:0]              update_pc,
    input  logic                         update_backward, // its offset is negative
    input  logic                         update_taken,    // its outcome
    input  logic [1:0]                   update_counter   // its counter as read at fetch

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

    // ---- The return-address stack ----
    localparam int RW = $clog2(RAS_DEPTH);

    // a link register is x1 or x5
    logic is_jalr, link_rd, link_rs1, push, pop, is_return;

    assign is_jalr  = (instr[6:0] == 7'b1100111) && (instr[14:12] == 3'b000);
    assign link_rd  = instr[11:7] == 5'd1 || instr[11:7] == 5'd5;
    assign link_rs1 = instr[19:15] == 5'd1 || instr[19:15] == 5'd5;
    assign push     = (is_jal || is_jalr) && link_rd;
    assign pop      = is_jalr && link_rs1 && instr[11:7] != instr[19:15];
    // predicted when its offset is 0, so EX compares rs1 alone
    assign is_return = pop && instr[31:20] == 12'b0;

    logic [XLEN-1:0] stack [RAS_DEPTH];
    logic [RW-1:0]   top; // the newest entry

    assign ras_ptr = (push && !pop) ? top + 1'b1 : (pop && !push) ? top - 1'b1 : top;

    always_ff @(posedge clk) begin

        if (rst) begin
            top <= '0;
            for (int i = 0; i < RAS_DEPTH; i++) stack[i] <= RESET_VECTOR;
        end

        else if (restore) begin
            top <= restore_ptr;
        end

        else if (advance) begin
            top <= ras_ptr;
            // a pop and push at once replaces the newest
            if (push) stack[ras_ptr] <= pc_plus4;
        end

    end

    // The counter table
    logic [1:0] table_mem [ENTRIES];

    // Zero in simulation only; synthesis and formal leave it arbitrary, as
    // what the table predicts must never change what the core computes
`ifndef RISCV_FORMAL
    initial
        for (int i = 0; i < ENTRIES; i++) table_mem[i] = 2'b00;
`endif

    always_ff @(posedge clk) counter <= table_mem[fetch_addr[IW+1:2]];

    assign taken = is_jal | is_return | (is_branch & (instr[31] ^ counter[1]));
    // AND-OR, not a mux: synthesis would merge the two adders into one, with
    // the decode in front of it
    assign target = ({XLEN{is_return}}           & stack[top]) |
                    ({XLEN{is_jal}}              & target_j)   |
                    ({XLEN{!is_return && !is_jal}} & target_b);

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
