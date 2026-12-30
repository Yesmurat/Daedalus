/*
Return-address stack: a ring of DEPTH return addresses and a pointer to the
newest. It follows the spec's hints - a call writes a link register (x1, x5),
a return jumps through one - as instructions leave fetch. Each carries the
pointer it leaves behind, restored when it redirects fetch, which undoes what
the wrong path pushed and popped (its pointer, not entries it overwrote).
*/
module ras #(

    parameter int        XLEN         = 64,
    parameter int        DEPTH        = 4,  // a power of two, at least 2
    parameter [XLEN-1:0] RESET_VECTOR = '0  // the contents at reset

) (

    input  logic                     clk,
    input  logic                     rst,

    input  logic [31:0]              instr,      // the instruction at fetch
    input  logic [XLEN-1:0]          pc_plus4,   // what a call there pushes
    input  logic                     advance,    // it goes on to ID
    output logic                     is_return,  // a return: predict target
    output logic [XLEN-1:0]          target,     // the newest return address
    output logic [$clog2(DEPTH)-1:0] ptr,        // the pointer after it

    input  logic                     restore,    // a redirect from MEM:
    input  logic [$clog2(DEPTH)-1:0] restore_ptr // back to its pointer

);

    localparam int RW = $clog2(DEPTH);

    // a link register is x1 or x5
    logic is_jal, is_jalr, link_rd, link_rs1, push, pop;

    assign is_jal   = (instr[6:0] == 7'b1101111);
    assign is_jalr  = (instr[6:0] == 7'b1100111) && (instr[14:12] == 3'b000);
    assign link_rd  = instr[11:7] == 5'd1 || instr[11:7] == 5'd5;
    assign link_rs1 = instr[19:15] == 5'd1 || instr[19:15] == 5'd5;
    assign push     = (is_jal || is_jalr) && link_rd;
    assign pop      = is_jalr && link_rs1 && instr[11:7] != instr[19:15];
    // predicted when its offset is 0, so EX compares rs1 alone
    assign is_return = pop && instr[31:20] == 12'b0;

    logic [XLEN-1:0] stack [DEPTH];
    logic [RW-1:0]   top; // the newest entry

    assign target = stack[top];
    assign ptr    = (push && !pop) ? top + 1'b1 : (pop && !push) ? top - 1'b1 : top;

    always_ff @(posedge clk) begin

        if (rst) begin
            top <= '0;
            for (int i = 0; i < DEPTH; i++) stack[i] <= RESET_VECTOR;
        end

        else if (restore) begin
            top <= restore_ptr;
        end

        else if (advance) begin
            top <= ptr;
            // a pop and push at once replaces the newest
            if (push) stack[ptr] <= pc_plus4;
        end

    end

endmodule // ras
