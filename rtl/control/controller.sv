module controller (

    input  logic [6:0] op,
    input  logic [2:0] funct3,
    input  logic [6:0] funct7,
    output logic       RegWriteD,
    output logic [1:0] ResultSrcD,
    output logic       MemWriteD,
    output logic       MemReadD,
    output logic       JumpD,
    output logic       BranchD,
    output logic [3:0] ALUControlD,
    output logic       ALUSrcD,
    output logic [2:0] ImmSrcD,
    output logic       SrcAsrcD,
    output logic [2:0] funct3D,
    output logic       jumpRegD,
    output logic       MulD,     // M extension: mul, mulh, mulhsu, mulhu
    output logic       DivD      //              div, divu, rem, remu

);

    logic [1:0] ALUOp;
    logic [1:0] ResultSrcBase;
    logic       MExt;
    assign funct3D = funct3;

    maindec main_decoder (

        .op         ( op         ),
        .ResultSrcD ( ResultSrcBase ),
        .MemWriteD  ( MemWriteD  ),
        .MemReadD   ( MemReadD   ),
        .BranchD    ( BranchD    ),
        .ALUSrcD    ( ALUSrcD    ),
        .RegWriteD  ( RegWriteD  ),
        .JumpD      ( JumpD      ),
        .ImmSrcD    ( ImmSrcD    ),
        .ALUOp      ( ALUOp      ),
        .SrcAsrcD   ( SrcAsrcD   ),
        .jumpRegD   ( jumpRegD   )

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
    assign MExt       = (op == 7'b0110011) && (funct7 == 7'b0000001);
    assign MulD       = MExt && !funct3[2];
    assign DivD       = MExt && funct3[2];
    assign ResultSrcD = MExt ? 2'b01 : ResultSrcBase;

endmodule
