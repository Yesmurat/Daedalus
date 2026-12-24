/*
An instruction's immediate (I, S, B, J, U, or a CSR's zimm and
address), extended to XLEN bits.
*/
module extend #(parameter int XLEN = 64) (

    input  logic [31:0]     instr,
    input  logic [2:0]      immsrc,
    output logic [XLEN-1:0] immext

);

    always_comb begin

        case (immsrc)

            3'b000: immext = {{(XLEN-12){instr[31]}}, instr[31:20]};                                // I-type
            3'b001: immext = {{(XLEN-12){instr[31]}}, instr[31:25], instr[11:7]};                   // S-type
            3'b010: immext = {{(XLEN-12){instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};   // B-type (branches)
            3'b011: immext = {{(XLEN-20){instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0}; // J-type (jal)
            3'b100: immext = XLEN'($signed({instr[31:12], 12'b0}));                                 // U-type
            3'b101: immext = XLEN'({instr[19:15], instr[31:20]});                                   // CSR: zimm, address

            default: immext = 'x; // undefined

        endcase

    end

endmodule // extend
