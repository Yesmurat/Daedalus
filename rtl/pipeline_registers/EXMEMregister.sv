// EX -> MEM pipeline register
module EXMEMregister (

    input  logic        clk,
    input  logic        clr,

    // EX stage control signals
    input  logic        RegWriteE,
    input  logic [1:0]  ResultSrcE,
    input  logic        MemWriteE,
    input  logic [2:0]  funct3E,
    input  logic        PCSrcE,    // branch taken / jump, resolved in EX

    // MEM stage control signals
    output logic        RegWriteM,
    output logic [1:0]  ResultSrcM,
    output logic        MemWriteM,
    output logic [2:0]  funct3M,
    output logic        PCSrcM,    // redirect the PC to PCTargetM this cycle

    // Datapath inputs & outputs
    input  logic [31:0] ALUResultE,
    input  logic [31:0] WriteDataE,
    input  logic [4:0]  RdE,
    input  logic [31:0] ImmExtE,
    input  logic [31:0] PCPlus4E,
    input  logic [31:0] PCTargetE,

    output logic [31:0] ALUResultM,
    output logic [31:0] WriteDataM,
    output logic [4:0]  RdM,
    output logic [31:0] ImmExtM,
    output logic [31:0] PCPlus4M,
    output logic [31:0] PCTargetM

);

    always_ff @(posedge clk) begin

        if (clr) begin

            RegWriteM  <= 1'b0;
            ResultSrcM <= 2'b0;
            MemWriteM  <= 1'b0;
            funct3M    <= 3'b0;
            PCSrcM     <= 1'b0;

            ALUResultM <= 32'b0;
            WriteDataM <= 32'b0;
            RdM        <= 5'b0;
            ImmExtM    <= 32'b0;
            PCPlus4M   <= 32'b0;
            PCTargetM  <= 32'b0;

        end else begin

            // While a redirect is under way (PCSrcM), the instruction in EX
            // is on the wrong path: entering MEM it becomes a bubble - no
            // register or memory write, and no redirect of its own.
            if (PCSrcM) begin

                RegWriteM <= 1'b0;
                MemWriteM <= 1'b0;
                PCSrcM    <= 1'b0;

            end else begin

                RegWriteM <= RegWriteE;
                MemWriteM <= MemWriteE;
                PCSrcM    <= PCSrcE;

            end

            ResultSrcM <= ResultSrcE;
            funct3M    <= funct3E;

            ALUResultM <= ALUResultE;
            WriteDataM <= WriteDataE;
            RdM        <= RdE;
            ImmExtM    <= ImmExtE;
            PCPlus4M   <= PCPlus4E;
            PCTargetM  <= PCTargetE;

        end

    end

endmodule // EX/MEM pipeline register
