/*
The ALU: add, sub, shifts, compares and logic, as aludec.sv picks; the
W forms on the low word, their result sign-extended.
*/
module alu #(parameter int XLEN = 64) (

    input  logic [XLEN-1:0] d0,
    input  logic [XLEN-1:0] d1,
    input  logic [3:0]      s,
    input  logic            word, // the W forms: 32 bits, sign-extended
    output logic [XLEN-1:0] y

);

    localparam int SHW = $clog2(XLEN); // shift-amount bits

    // A W form shifts the low word: zeros above it, or its sign for sraw
    logic [XLEN-1:0] a, r;
    logic [SHW-1:0]  shamt;

    assign a     = !word        ? d0 :
                   s == 4'b1001 ? XLEN'($signed(d0[31:0])) : XLEN'(d0[31:0]);
    assign shamt = {d1[SHW-1] & ~word, d1[SHW-2:0]};
    assign y     = word ? XLEN'($signed(r[31:0])) : r;

    always_comb begin

        case (s)

            4'b0000: r = a + d1;                                       // add/addi
            4'b0001: r = a - d1;                                       // sub
            4'b0111: r = a << shamt;                                   // sll/slli
            4'b0101: r = ($signed(a) < $signed(d1)) ? XLEN'(1) : '0;   // slt/slti   (signed)
            4'b0110: r = (a < d1) ? XLEN'(1) : '0;                     // sltu/sltiu (unsigned)
            4'b0100: r = a ^ d1;                                       // xor/xori
            4'b1001: r = $signed(a) >>> shamt;                         // sra/srai
            4'b1000: r = a >> shamt;                                   // srl/srli
            4'b0011: r = a | d1;                                       // or/ori
            4'b0010: r = a & d1;                                       // and/andi

            default: r = '0;

        endcase

    end

endmodule // alu
