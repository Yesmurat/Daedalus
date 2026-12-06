// MEM -> WB pipeline register
module MEMWBregister (

    input  logic        clk,
    input  logic        clr,
    input  logic        en,    // 0 = hold: the data memory is stalling (see hazard.sv)
    input  logic        bubble, // the instruction in MEM traps: it doesn't write back

    // MEM stage control signals
    input  logic        RegWriteM,
    input  logic [1:0]  ResultSrcM,

    // WB stage signals
    output logic        RegWriteW,
    output logic [1:0]  ResultSrcW,

    // Datapath inputs & outputs
    input  logic [31:0] ALUResultM,
    input  logic [31:0] load_data,
    input  logic [4:0]  RdM,
    input  logic [31:0] ImmExtM,
    input  logic [31:0] PCPlus4M,

    output logic [31:0] ALUResultW,
    output logic [31:0] ReadDataW,
    output logic [4:0]  RdW,
    output logic [31:0] ImmExtW,
    output logic [31:0] PCPlus4W

);

    always_ff @(posedge clk) begin

        if (clr) begin

            RegWriteW  <= 1'b0;
            ResultSrcW <= 2'b0;

            ALUResultW <= 32'b0;
            ReadDataW  <= 32'b0;
            RdW        <= 5'b0;
            ImmExtW    <= 32'b0;
            PCPlus4W   <= 32'b0;

        end else if (en) begin

            RegWriteW  <= RegWriteM & ~bubble;
            ResultSrcW <= ResultSrcM;

            ALUResultW <= ALUResultM;
            ReadDataW  <= load_data;
            RdW        <= RdM;
            ImmExtW    <= ImmExtM;
            PCPlus4W   <= PCPlus4M;

        end

    end

endmodule // MEM/WB pipeline register
