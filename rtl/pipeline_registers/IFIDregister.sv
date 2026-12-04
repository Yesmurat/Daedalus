module IFIDregister (

    input  logic        clk,
    input  logic        clr,
    input  logic        en,
    input  logic [31:0] RD_instr,
    input  logic [31:0] PCF,
    input  logic [31:0] PCPlus4F,
    output logic [31:0] InstrD,
    output logic [31:0] PCD,
    output logic [31:0] PCPlus4D,
    output logic        validD

);

    // clr is FlushD | (global reset). A flush only has to stop the
    // instruction in ID from doing anything, so it clears validD alone and
    // the datapath fields keep loading as normal - IDEXregister squashes the
    // control signals of an invalid instruction on its way into EX. Clearing
    // every field here instead put a ~100-flop fan-out at the end of the
    // core's critical path (branch resolve -> PCSrcE -> FlushD).
    //
    // Clears synchronously, which is required here, not just style: FlushD
    // is derived combinationally from PCSrcE, which depends on this
    // pipeline's own EX-stage outputs, so an async clear off that feedback
    // path would cause spurious/missed clears.
    always_ff @(posedge clk) begin

        if (en) begin

            InstrD   <= RD_instr;
            PCD      <= PCF;
            PCPlus4D <= PCPlus4F;

        end

        if (clr)     validD <= 1'b0;
        else if (en) validD <= 1'b1;

    end

endmodule // ID stage register
