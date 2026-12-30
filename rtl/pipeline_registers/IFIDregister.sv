// IF -> ID pipeline register
module IFIDregister #(

    parameter int XLEN = 64,
    parameter int RW   = 2    // the return-address stack's pointer

) (

    input  logic            clk,
    input  logic            clr,
    input  logic            en,
    input  logic [31:0]     RD_instr,
    input  logic            IMemFault,   // the fetch was refused
    input  logic [XLEN-1:0] PCF,
    input  logic [XLEN-1:0] PCPlus4F,
    input  logic            predTakenF,  // IF predicted it taken (branch_predictor.sv)
    input  logic [1:0]      predCtrF,    // ... using this counter
    input  logic [XLEN-1:0] predTargetF, // its predicted target
    input  logic [RW-1:0]   rasPtrF,
    output logic [31:0]     InstrD,
    output logic            FaultD,      // ... InstrD is zero then: illegal, no effects
    output logic [XLEN-1:0] PCD,
    output logic [XLEN-1:0] PCPlus4D,
    output logic            predTakenD,
    output logic [1:0]      predCtrD,
    output logic [XLEN-1:0] predTargetD,
    output logic [RW-1:0]   rasPtrD,
    output logic            validD

);

    // A flush (clr: FlushD or reset) clears validD alone, keeping its fan-out
    // small; IDEXregister squashes an invalid instruction's controls.
    always_ff @(posedge clk) begin

        if (en) begin

            InstrD      <= IMemFault ? '0 : RD_instr;
            FaultD      <= IMemFault;
            PCD         <= PCF;
            PCPlus4D    <= PCPlus4F;
            predTakenD  <= predTakenF;
            predCtrD    <= predCtrF;
            predTargetD <= predTargetF;
            rasPtrD     <= rasPtrF;

        end

        if (clr)     validD <= 1'b0;
        else if (en) validD <= 1'b1;

    end

endmodule // IFIDregister
