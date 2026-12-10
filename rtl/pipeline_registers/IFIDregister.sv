module IFIDregister #(parameter int XLEN = 32) (

    input  logic            clk,
    input  logic            clr,
    input  logic            en,
    input  logic [31:0]     RD_instr,
    input  logic [XLEN-1:0] PCF,
    input  logic [XLEN-1:0] PCPlus4F,
    input  logic            predTakenF, // IF predicted it taken (branch_predict.sv)
    input  logic [1:0]      predCtrF,   // ... using this counter
    output logic [31:0]     InstrD,
    output logic [XLEN-1:0] PCD,
    output logic [XLEN-1:0] PCPlus4D,
    output logic            predTakenD,
    output logic [1:0]      predCtrD,
    output logic            validD

);

    // A flush (clr: FlushD or reset) clears validD alone, keeping its fan-out
    // small; IDEXregister squashes an invalid instruction's controls.
    always_ff @(posedge clk) begin

        if (en) begin

            InstrD     <= RD_instr;
            PCD        <= PCF;
            PCPlus4D   <= PCPlus4F;
            predTakenD <= predTakenF;
            predCtrD   <= predCtrF;

        end

        if (clr)     validD <= 1'b0;
        else if (en) validD <= 1'b1;

    end

endmodule // ID stage register
