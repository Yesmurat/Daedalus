module extend (

    input  logic [31:0] instr,
    input  logic [2:0]  immsrc,
    output logic [31:0] immext

);

    always_comb begin

        case (immsrc)

            3'b000: immext = {{20{instr[31]}}, instr[31:20]};                                // I-type
            3'b001: immext = {{20{instr[31]}}, instr[31:25], instr[11:7]};                   // S-type
            3'b010: immext = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};   // B-type (branches)
            3'b011: immext = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0}; // J-type (jal)
            3'b100: immext = {instr[31:12], 12'b0};                                          // U-type
            3'b101: immext = {15'b0, instr[19:15], instr[31:20]};                            // CSR: zimm, address

            default: immext = 32'bx; // undefined

        endcase

    end

endmodule
