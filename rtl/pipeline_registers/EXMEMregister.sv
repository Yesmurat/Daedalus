// EX -> MEM pipeline register
module EXMEMregister (

    input  logic        clk,
    input  logic        clr,
    input  logic        en,       // 0 = hold: the data memory is stalling (see hazard.sv)
    input  logic        bubble,   // a divide is holding in EX: nothing enters MEM

    // EX stage control signals
    input  logic        RegWriteE,
    input  logic [1:0]  ResultSrcE,
    input  logic        MemWriteE,
    input  logic [2:0]  funct3E,
    input  logic        PCSrcE,    // redirect needed, resolved in EX
    input  logic        MulE,      // M extension: MEM's result comes from
    input  logic        DivE,      //   the multiplier / the divider

    // MEM stage control signals
    output logic        RegWriteM,
    output logic [1:0]  ResultSrcM,
    output logic        MemWriteM,
    output logic [2:0]  funct3M,
    output logic        PCSrcM,    // redirect the PC to PCTargetM this cycle
    output logic        MulM,
    output logic        DivM,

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
            MulM       <= 1'b0;
            DivM       <= 1'b0;

            ALUResultM <= 32'b0;
            WriteDataM <= 32'b0;
            RdM        <= 5'b0;
            ImmExtM    <= 32'b0;
            PCPlus4M   <= 32'b0;
            PCTargetM  <= 32'b0;

        end else if (en) begin

            // While a redirect is under way (PCSrcM), the instruction in EX
            // is on the wrong path: entering MEM it becomes a bubble - no
            // register or memory write, and no redirect of its own. Likewise
            // while a divide holds in EX: it isn't moving on yet.
            if (PCSrcM || bubble) begin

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
            MulM       <= MulE;
            DivM       <= DivE;

            ALUResultM <= ALUResultE;
            WriteDataM <= WriteDataE;
            RdM        <= RdE;
            ImmExtM    <= ImmExtE;
            PCPlus4M   <= PCPlus4E;
            PCTargetM  <= PCTargetE;

        end

    end

endmodule // EX/MEM pipeline register
