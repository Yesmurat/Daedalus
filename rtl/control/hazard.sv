/*
Hazards: the forwarding selects (worked out in ID), the load-use and
busy-unit stalls, the flushes a redirect from MEM makes, and the
memories' stalls.
*/
module hazard (

    input  logic [4:0] Rs1D,
    input  logic [4:0] Rs2D,
    input  logic [4:0] RdE,
    input  logic       RegWriteE,
    input  logic       RedirectM,
    input  logic       ResultNotALUE,
    input  logic [4:0] RdM,
    input  logic       RegWriteM,
    input  logic       BusyE,     // a divide or multiply in EX isn't done yet
    input  logic       IMemStall, // the instruction at PCF isn't there yet
    input  logic       DMemStall, // the data access in MEM isn't done yet
    output logic       StallF,
    output logic       StallD,
    output logic       StallE,
    output logic       StallM,
    output logic       StallW,
    output logic       FlushD,
    output logic       FlushE,
    output logic       FlushM,
    output logic [1:0] ForwardAD, // registered into ID/EX as ForwardAE
    output logic [1:0] ForwardBD  // registered into ID/EX as ForwardBE

);

    logic lwStall;

    // Forwarding selects for the instruction entering EX (10 = MEM, 01 = WB),
    // computed in ID to keep the compares off EX's path - exact, as next
    // cycle's MEM and WB producers are today's EX and MEM ones.
    always_comb begin

        if ((Rs1D == RdE) && RegWriteE && (Rs1D != 0))      ForwardAD = 2'b10;
        else if ((Rs1D == RdM) && RegWriteM && (Rs1D != 0)) ForwardAD = 2'b01;
        else                                                ForwardAD = 2'b00;

        if ((Rs2D == RdE) && RegWriteE && (Rs2D != 0))      ForwardBD = 2'b10;
        else if ((Rs2D == RdM) && RegWriteM && (Rs2D != 0)) ForwardBD = 2'b01;
        else                                                ForwardBD = 2'b00;

    end

    // Stall a cycle when EX's result isn't the ALU's (a load, multiply,
    // divide, lui, jal or jalr): MEM forwards only ALU results, WB the rest.
    // Not just loads - a predicted jal's target follows it directly.
    assign lwStall = ResultNotALUE & (RdE != 5'd0) &
                     ((Rs1D == RdE) | (Rs2D == RdE));

    // A redirect from MEM (mispredict, jalr, trap, mret) flushes IF/ID and
    // ID/EX (EXMEMregister squashes EX) and beats a wrong-path load-use
    // stall. A busy unit holds IF to EX, bubbles going into MEM. An instruction
    // stall holds fetch only; a data stall freezes everything and wins.
    logic frontStall;
    assign frontStall = (lwStall | BusyE) & ~RedirectM;

    assign StallF = frontStall | (IMemStall & ~RedirectM) | DMemStall;
    assign StallD = frontStall | DMemStall;
    assign StallE = BusyE | DMemStall;
    assign StallM = DMemStall;
    assign StallW = DMemStall;
    assign FlushD = (RedirectM | (IMemStall & ~frontStall)) & ~DMemStall;
    assign FlushE = lwStall | RedirectM;
    assign FlushM = BusyE;

endmodule // hazard
