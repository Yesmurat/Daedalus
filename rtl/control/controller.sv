/*
Decodes the instruction in ID: maindec.sv by opcode, aludec.sv, and here
the M extension, system instructions and legality. An illegal instruction
(IllegalD) has its other controls cleared and traps in MEM.
*/
module controller #(parameter int XLEN = 32) (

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
    output logic        FenceID,  // fence.i (Zifencei): its other fields are ignored
    output logic        WordD,    // RV64's 32-bit operations (addw, mulw ...)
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

    maindec #(.XLEN(XLEN)) main_decoder (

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

    localparam bit RV64 = XLEN == 64;

    assign WordD = RV64 && (op == 7'b0011011 || op == 7'b0111011);

    // M extension (funct7 0000001): results come in MEM, so it takes the
    // loads' result source (01) - forwarded from WB, a dependent stalls.
    assign MExt = (op == 7'b0110011 || (RV64 && op == 7'b0111011)) && (funct7 == 7'b0000001);

    // System: CSR accesses happen in MEM (result source 01); ImmSrc 101 packs
    // the CSR address and zimm. wfi is a no-op.
    logic Wfi;

    assign SystemOp = op == 7'b1110011;
    assign CsrD     = SystemOp && funct3[1:0] != 2'b00;
    assign EcallD   = instr == 32'h00000073;
    assign EbreakD  = instr == 32'h00100073;
    assign MretD    = instr == 32'h30200073;
    assign Wfi      = instr == 32'h10500073;

    // Legality, by opcode
    logic legal;

    // An immediate shift's upper bits: RV64's amounts take funct7's low bit
    logic shift_zero, shift_arith;

    assign shift_zero  = RV64 ? funct7[6:1] == 6'b000000 : funct7 == 7'b0000000;
    assign shift_arith = RV64 ? funct7[6:1] == 6'b010000 : funct7 == 7'b0100000;

    always_comb begin
        case (op)
            7'b0000011: legal = funct3 != 3'b111 && (RV64 || (funct3 != 3'b011 && funct3 != 3'b110)); // loads
            7'b0100011: legal = funct3[2] == 1'b0 && (RV64 || funct3 != 3'b011);          // stores
            7'b0110011: legal = funct7 == 7'b0000000 || funct7 == 7'b0000001 ||           // R-type
                                (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101));
            7'b0010011: legal = funct3 == 3'b001 ? shift_zero :                           // OP-IMM
                                funct3 == 3'b101 ? shift_zero || shift_arith :
                                1'b1;
            7'b0011011: legal = RV64 && (funct3 == 3'b000 ||                              // OP-IMM-32
                                (funct3 == 3'b001 && funct7 == 7'b0000000) ||
                                (funct3 == 3'b101 && (funct7 == 7'b0000000 || funct7 == 7'b0100000)));
            7'b0111011: legal = RV64 && (                                                 // OP-32
                                (funct7 == 7'b0000000 && (funct3 == 3'b000 || funct3 == 3'b001 || funct3 == 3'b101)) ||
                                (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101)) ||
                                (funct7 == 7'b0000001 && (funct3 == 3'b000 || funct3[2])));
            7'b1100011: legal = funct3 != 3'b010 && funct3 != 3'b011;                     // branches
            7'b1100111: legal = funct3 == 3'b000;                                         // jalr
            7'b0110111, 7'b0010111, 7'b1101111: legal = 1'b1;                             // lui, auipc, jal
            7'b0001111: legal = funct3 == 3'b000 || funct3 == 3'b001;                     // fence (a no-op), fence.i
            7'b1110011: legal = CsrD ? funct3 != 3'b100 : EcallD || EbreakD || MretD || Wfi;
            default:    legal = 1'b0;
        endcase
    end

    assign IllegalD = !legal;
    assign FenceID  = legal && op == 7'b0001111 && funct3 == 3'b001;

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
