module IFIDregister (

    input  logic        clk,
    input  logic        clr,
    input  logic        en,
    input  logic [31:0] RD_instr,
    input  logic [31:0] PCF,
    input  logic [31:0] PCPlus4F,
    input  logic        predTakenF, // IF predicted it taken (branch_predict.sv)
    input  logic [1:0]  predCtrF,   // ... using this counter
    output logic [31:0] InstrD,
    output logic [31:0] PCD,
    output logic [31:0] PCPlus4D,
    output logic        predTakenD,
    output logic [1:0]  predCtrD,
    output logic        validD

);

    // clr is FlushD | (global reset), FlushD being a taken branch/jump's
    // redirect (see hazard.sv). A flush only has to stop the instruction in
    // ID from doing anything, so it clears validD alone and the datapath
    // fields keep loading as normal - IDEXregister squashes the control
    // signals of an invalid instruction on its way into EX. Clearing every
    // field instead puts a large fan-out on the redirect path.
    //
    // Synchronous, like every register in the core.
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
