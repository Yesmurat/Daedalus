module hazard (

    input  logic [4:0] Rs1D,
    input  logic [4:0] Rs2D,
    input  logic [4:0] Rs1E,
    input  logic [4:0] Rs2E,
    input  logic [4:0] RdE,
    input  logic       PCSrcE,
    input  logic       ResultSrcE_zero,
    input  logic [4:0] RdM,
    input  logic       RegWriteM,
    input  logic [4:0] RdW,
    input  logic       RegWriteW,
    output logic       StallF,
    output logic       StallD,
    output logic       FlushD,
    output logic       FlushE,
    output logic [1:0] ForwardAE,
    output logic [1:0] ForwardBE

);

    logic lwStall;

    always_comb begin

        // Forward to solve data hazards when possible
        if ((Rs1E == RdM) && RegWriteM && (Rs1E != 0))      ForwardAE = 2'b10;
        else if ((Rs1E == RdW) && RegWriteW && (Rs1E != 0)) ForwardAE = 2'b01;
        else                                                ForwardAE = 2'b00;

        if ((Rs2E == RdM) && RegWriteM && (Rs2E != 0))      ForwardBE = 2'b10;
        else if ((Rs2E == RdW) && RegWriteW && (Rs2E != 0)) ForwardBE = 2'b01;
        else                                                ForwardBE = 2'b00;

    end

    // Stall when the instruction in EX can't be forwarded from MEM next cycle.
    // ResultSrcE[0] covers loads (01) - data not back yet - and also lui (11),
    // whose result is ImmExtW selected in WB: its ALUResultM is PC+imm, so a
    // MEM->EX forward would be wrong. Stalling one cycle makes the dependent
    // instruction pick lui's value up via the WB forward path instead. Don't
    // narrow this to loads only.
    //
    // RdE == x0 never needs a stall: x0 reads as zero and is never forwarded.
    assign lwStall = ResultSrcE_zero & (RdE != 5'd0) &
                     ((Rs1D == RdE) | (Rs2D == RdE));
    assign StallF  = lwStall;
    assign StallD  = lwStall;

    // Flush when a branch is taken, jump occurs, or a load introduces a bubble
    assign FlushD = PCSrcE ? 1'b1 : 1'b0;
    assign FlushE = (lwStall | PCSrcE) ? 1'b1 : 1'b0;

endmodule
