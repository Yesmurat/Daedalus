module IDEXregister (

    input  logic        clk,
    input  logic        clr,

    // ID stage control signals
    input  logic        RegWriteD,
    input  logic [1:0]  ResultSrcD,
    input  logic        MemWriteD,
    input  logic        JumpD,
    input  logic        BranchD,
    input  logic [3:0]  ALUControlD,
    input  logic        ALUSrcD,
    input  logic        SrcAsrcD,
    input  logic [2:0]  funct3D,
    input  logic        jumpRegD,

    // EX stage control signals
    output logic        RegWriteE,
    output logic [1:0]  ResultSrcE,
    output logic        MemWriteE,
    output logic        JumpE,
    output logic        BranchE,
    output logic [3:0]  ALUControlE,
    output logic        ALUSrcE,
    output logic        SrcAsrcE,
    output logic [2:0]  funct3E,
    output logic        jumpRegE,

    // Datapath inputs & outputs
    input  logic [31:0] RD1,
    input  logic [31:0] RD2,
    input  logic [31:0] PCD,
    input  logic [4:0]  Rs1D,
    input  logic [4:0]  Rs2D,
    input  logic [4:0]  RdD,
    input  logic [31:0] ImmExtD,
    input  logic [31:0] PCPlus4D,

    output logic [31:0] RD1E,
    output logic [31:0] RD2E,
    output logic [31:0] PCE,
    output logic [4:0]  Rs1E,
    output logic [4:0]  Rs2E,
    output logic [4:0]  RdE,
    output logic [31:0] ImmExtE,
    output logic [31:0] PCPlus4E

);

    // clr is FlushE | (global reset); see IFIDregister for why this must be
    // a synchronous clear rather than an async one derived from PCSrcE.
    always_ff @(posedge clk) begin

        if (clr) begin

            RegWriteE   <= 1'b0;
            ResultSrcE  <= 2'b0;
            MemWriteE   <= 1'b0;
            JumpE       <= 1'b0;
            BranchE     <= 1'b0;
            ALUControlE <= 4'b0;
            ALUSrcE     <= 1'b0;
            SrcAsrcE    <= 1'b0;
            funct3E     <= 3'b0;
            jumpRegE    <= 1'b0;

            RD1E     <= 32'b0;
            RD2E     <= 32'b0;
            PCE      <= 32'b0;
            Rs1E     <= 5'b0;
            Rs2E     <= 5'b0;
            RdE      <= 5'b0;
            ImmExtE  <= 32'b0;
            PCPlus4E <= 32'b0;

        end else begin

            RegWriteE   <= RegWriteD;
            ResultSrcE  <= ResultSrcD;
            MemWriteE   <= MemWriteD;
            JumpE       <= JumpD;
            BranchE     <= BranchD;
            ALUControlE <= ALUControlD;
            ALUSrcE     <= ALUSrcD;
            SrcAsrcE    <= SrcAsrcD;
            funct3E     <= funct3D;
            jumpRegE    <= jumpRegD;

            RD1E     <= RD1;
            RD2E     <= RD2;
            PCE      <= PCD;
            Rs1E     <= Rs1D;
            Rs2E     <= Rs2D;
            RdE      <= RdD;
            ImmExtE  <= ImmExtD;
            PCPlus4E <= PCPlus4D;

        end

    end

endmodule // ID/EX pipeline register
