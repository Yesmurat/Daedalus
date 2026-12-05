// Static branch prediction at fetch.
//
// Decodes the instruction coming out of the instruction memory in IF and
// predicts it taken if it's a jal, or a conditional branch with a backward
// offset - most likely a loop. A predicted-taken instruction redirects fetch
// to its target straight away, so when the prediction is right it costs no
// cycles. EX checks the prediction (it travels with the instruction), and a
// wrong one is redirected from MEM, as every taken branch was before.
//
// jal is always right: it's always taken, and its target is PC + imm. jalr
// isn't predicted - its target is in a register - so it's redirected from
// MEM.
module branch_predict (

    input  logic [31:0] instr,  // the instruction at pc
    input  logic [31:0] pc,
    output logic        taken,  // predicted taken: fetch target next
    output logic [31:0] target

);

    logic        is_branch, is_jal;
    logic [31:0] imm;

    assign is_branch = (instr[6:0] == 7'b1100011);
    assign is_jal    = (instr[6:0] == 7'b1101111);

    // B-type and J-type immediates; a negative one means a backward branch.
    assign imm = is_jal ? {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0}
                        : {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};

    assign taken  = is_jal | (is_branch & instr[31]);
    assign target = pc + imm;

endmodule // Branch prediction
