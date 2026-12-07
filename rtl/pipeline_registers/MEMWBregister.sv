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
    input  logic [31:0] ExecResultM, // ALU result, PC+4 or immediate
    input  logic [31:0] MemResultM,  // load data, multiply, divide or CSR
    input  logic [4:0]  RdM,
    input  logic [31:0] PCPlus4M,

    output logic [31:0] ExecResultW,
    output logic [31:0] MemResultW,
    output logic [4:0]  RdW,
    output logic [31:0] PCPlus4W

);

    always_ff @(posedge clk) begin

        if (clr) begin

            RegWriteW  <= 1'b0;
            ResultSrcW <= 2'b0;

            ExecResultW <= 32'b0;
            MemResultW  <= 32'b0;
            RdW         <= 5'b0;
            PCPlus4W    <= 32'b0;

        end

        else if (en) begin

            RegWriteW  <= RegWriteM & ~bubble;
            ResultSrcW <= ResultSrcM;

            ExecResultW <= ExecResultM;
            MemResultW  <= MemResultM;
            RdW         <= RdM;
            PCPlus4W    <= PCPlus4M;

        end

    end

endmodule // MEM/WB pipeline register
