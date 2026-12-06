// Decodes the instruction in ID into the pipeline's control signals: the
// main decoder (maindec.sv) by opcode, the ALU decoder (aludec.sv), and
// here the M extension, the system instructions, and legality.
//
// Anything that isn't a legal RV32IM + Zicsr instruction of this machine-mode
// core - an unknown opcode or function code, a 16-bit encoding, fence.i
// (no Zifencei) - is IllegalD: every other control signal is cleared, so it
// does nothing on its way to MEM, where it traps (csr.sv).
module controller (

    input  logic [31:0] instr,

    output logic        RegWriteD,
    output logic [1:0]  ResultSrcD,
    output logic        MemWriteD,
    output logic        MemReadD,
    output logic        JumpD,
    output logic        BranchD,
    output logic [3:0]  ALUControlD,
    output logic        ALUSrcD,
    output logic [2:0]  ImmSrcD,
    output logic        SrcAsrcD,
    output logic [2:0]  funct3D,
    output logic        jumpRegD,
    output logic        MulD,     // M extension: mul, mulh, mulhsu, mulhu
    output logic        DivD,     //              div, divu, rem, remu
    output logic        CsrD,     // csrrw, csrrs, csrrc and their immediate forms
    output logic        EcallD,
    output logic        EbreakD,
    output logic        MretD,
    output logic        IllegalD

);

    logic [6:0] op, funct7;
    logic [2:0] funct3;

    assign op      = instr[6:0];
    assign funct3  = instr[14:12];
    assign funct7  = instr[31:25];
    assign funct3D = funct3;

    logic [1:0] ALUOp;
    logic [1:0] ResultSrcBase;
    logic       RegWriteBase, MemWriteBase, MemReadBase, JumpBase, BranchBase;
    logic [2:0] ImmSrcBase;
    logic       MExt, SystemOp;

    maindec main_decoder (

        .op         ( op            ),
        .ResultSrcD ( ResultSrcBase ),
        .MemWriteD  ( MemWriteBase  ),
        .MemReadD   ( MemReadBase   ),
        .BranchD    ( BranchBase    ),
        .ALUSrcD    ( ALUSrcD       ),
        .RegWriteD  ( RegWriteBase  ),
        .JumpD      ( JumpBase      ),
        .ImmSrcD    ( ImmSrcBase    ),
        .ALUOp      ( ALUOp         ),
        .SrcAsrcD   ( SrcAsrcD      ),
        .jumpRegD   ( jumpRegD      )

    );

    aludec alu_decoder (

        .opb5       ( op[5]       ),
        .funct3     ( funct3      ),
        .funct7b5   ( funct7[5]   ),
        .ALUOp      ( ALUOp       ),
        .ALUControl ( ALUControlD )

    );

    // M extension: R-type with funct7 = 0000001. Its results come out of the
    // multiplier and divider in MEM, alongside load data, so it takes the
    // loads' result source (01): written back from MEM's result, forwarded
    // from WB, and an instruction using it straight away stalls a cycle (see
    // hazard.sv). The ALU's result for it is computed and ignored.
    assign MExt = (op == 7'b0110011) && (funct7 == 7'b0000001);

    // System instructions (opcode 1110011). The CSR instructions read and
    // write their CSR in MEM (csr.sv), so their result comes from MEM too
    // (01, like loads); ImmSrc 101 packs the CSR address and the 5-bit
    // immediate into ImmExt. wfi may be a no-op, and is.
    logic Wfi;

    assign SystemOp = op == 7'b1110011;
    assign CsrD     = SystemOp && funct3[1:0] != 2'b00;
    assign EcallD   = instr == 32'h00000073;
    assign EbreakD  = instr == 32'h00100073;
    assign MretD    = instr == 32'h30200073;
    assign Wfi      = instr == 32'h10500073;

    // Legality, by opcode
    logic legal;

    always_comb begin
        case (op)
            7'b0000011: legal = funct3 != 3'b011 && funct3 != 3'b110 && funct3 != 3'b111; // loads
            7'b0100011: legal = funct3[2] == 1'b0 && funct3 != 3'b011;                    // stores
            7'b0110011: legal = funct7 == 7'b0000000 || funct7 == 7'b0000001 ||           // R-type
                                (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101));
            7'b0010011: legal = funct3 == 3'b001 ? funct7 == 7'b0000000 :                 // OP-IMM
                                funct3 == 3'b101 ? funct7 == 7'b0000000 || funct7 == 7'b0100000 :
                                1'b1;
            7'b1100011: legal = funct3 != 3'b010 && funct3 != 3'b011;                     // branches
            7'b1100111: legal = funct3 == 3'b000;                                         // jalr
            7'b0110111, 7'b0010111, 7'b1101111: legal = 1'b1;                             // lui, auipc, jal
            7'b0001111: legal = funct3 == 3'b000;                                         // fence (a no-op)
            7'b1110011: legal = CsrD ? funct3 != 3'b100 : EcallD || EbreakD || MretD || Wfi;
            default:    legal = 1'b0;
        endcase
    end

    assign IllegalD = !legal;

    // An illegal instruction does nothing on its way to MEM
    assign RegWriteD  = legal && (RegWriteBase || CsrD);
    assign MemWriteD  = legal && MemWriteBase;
    assign MemReadD   = legal && MemReadBase;
    assign JumpD      = legal && JumpBase;
    assign BranchD    = legal && BranchBase;
    assign MulD       = legal && MExt && !funct3[2];
    assign DivD       = legal && MExt && funct3[2];
    assign ResultSrcD = (MExt || CsrD) ? 2'b01 : ResultSrcBase;
    assign ImmSrcD    = CsrD ? 3'b101 : ImmSrcBase;

endmodule
