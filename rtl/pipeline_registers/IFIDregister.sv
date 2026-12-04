module IFIDregister (

    input  logic        clk,
    input  logic        clr,
    input  logic        en,
    input  logic [31:0] RD_instr,
    input  logic [31:0] PCF,
    input  logic [31:0] PCPlus4F,
    output logic [31:0] InstrD,
    output logic [31:0] PCD,
    output logic [31:0] PCPlus4D

);

    // clr is FlushD | (global reset). Like every register in the core it
    // clears synchronously - and here that's required, not just style:
    // FlushD is derived combinationally from PCSrcE, which depends on this
    // pipeline's own EX-stage outputs, so an async clear off that feedback
    // path would cause spurious/missed clears.
    always_ff @(posedge clk) begin

        if (clr) begin

            InstrD   <= 32'b0;
            PCD      <= 32'b0;
            PCPlus4D <= 32'b0;

        end else if (en) begin

            InstrD   <= RD_instr;
            PCD      <= PCF;
            PCPlus4D <= PCPlus4F;

        end

    end

endmodule // ID stage register
