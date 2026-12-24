/*
The controls of an instruction's opcode (controller.sv adds the M
extension, system instructions and legality).
*/
module maindec (

    input  logic [6:0] op,
    output logic [1:0] ResultSrcD,
    output logic       MemWriteD,
    output logic       MemReadD,  // a load: the data memory is read
    output logic       BranchD,
    output logic       ALUSrcD,
    output logic       RegWriteD,
    output logic       JumpD,
    output logic [2:0] ImmSrcD,
    output logic [1:0] ALUOp,
    output logic       SrcAsrcD,
    output logic       jumpRegD

);

    always_comb begin

        // Defaults: inactive; each opcode sets what it needs
        RegWriteD  = 1'b0;
        ImmSrcD    = 3'b000;
        ALUSrcD    = 1'b0;
        MemWriteD  = 1'b0;
        MemReadD   = 1'b0;
        ResultSrcD = 2'b00;
        BranchD    = 1'b0;
        ALUOp      = 2'b00;
        JumpD      = 1'b0;
        SrcAsrcD   = 1'b0;
        jumpRegD   = 1'b0;

        case (op)

            7'b0000011: begin // I-type (loads)

                RegWriteD  = 1'b1;
                MemReadD   = 1'b1;
                ALUSrcD    = 1'b1;
                ResultSrcD = 2'b01;
                SrcAsrcD   = 1'b1;
                jumpRegD   = 1'b1;

            end

            7'b0100011: begin // S-type (stores)

                ImmSrcD   = 3'b001;
                ALUSrcD   = 1'b1;
                MemWriteD = 1'b1;
                SrcAsrcD  = 1'b1;
                jumpRegD  = 1'b1;

            end

            7'b0110011: begin // R-type

                RegWriteD = 1'b1;
                ALUOp     = 2'b10;
                SrcAsrcD  = 1'b1;
                jumpRegD  = 1'b1;

            end

            7'b0010011: begin // I-type (immediate ALU ops)

                RegWriteD = 1'b1;
                ALUSrcD   = 1'b1;
                ALUOp     = 2'b10;
                SrcAsrcD  = 1'b1;
                jumpRegD  = 1'b1;

            end

            7'b1100011: begin // B-type (branches)

                ImmSrcD  = 3'b010;
                BranchD  = 1'b1;
                ALUOp    = 2'b01;
                SrcAsrcD = 1'b1;

            end

            7'b0110111: begin // lui

                RegWriteD  = 1'b1;
                ImmSrcD    = 3'b100;
                ALUSrcD    = 1'b1;
                ResultSrcD = 2'b11;
                jumpRegD   = 1'b1;
                // SrcAsrcD left at its default: lui has no rs1 operand

            end

            7'b0010111: begin // auipc

                RegWriteD = 1'b1;
                ImmSrcD   = 3'b100;
                ALUSrcD   = 1'b1;
                jumpRegD  = 1'b1;

            end

            7'b1101111: begin // jal

                RegWriteD  = 1'b1;
                ImmSrcD    = 3'b011;
                ResultSrcD = 2'b10;
                JumpD      = 1'b1;
                SrcAsrcD   = 1'b1;

            end

            7'b1100111: begin // jalr

                RegWriteD  = 1'b1;
                ResultSrcD = 2'b10;
                JumpD      = 1'b1;
                SrcAsrcD   = 1'b1;
                jumpRegD   = 1'b1;

            end

            7'b0011011: begin // addiw, slliw, srliw, sraiw

                RegWriteD = 1'b1;
                ALUSrcD   = 1'b1;
                ALUOp     = 2'b10;
                SrcAsrcD  = 1'b1;
                jumpRegD  = 1'b1;

            end

            7'b0111011: begin // addw ... sraw, mulw ... remuw

                RegWriteD = 1'b1;
                ALUOp     = 2'b10;
                SrcAsrcD  = 1'b1;
                jumpRegD  = 1'b1;

            end

            default: ; // undefined

        endcase

    end

endmodule // maindec
