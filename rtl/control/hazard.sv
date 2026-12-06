module hazard (

    input  logic [4:0] Rs1D,
    input  logic [4:0] Rs2D,
    input  logic [4:0] RdE,
    input  logic       RegWriteE,
    input  logic       RedirectM,
    input  logic       ResultNotALUE,
    input  logic [4:0] RdM,
    input  logic       RegWriteM,
    input  logic       DivBusyE,  // a divide in EX isn't done yet (divider.sv)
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

    // Forwarding selects for the instruction in EX (10 = from MEM, 01 = from
    // WB), computed a cycle early from the instruction in ID so the register
    // compares stay off EX's critical path. That's exact because the next
    // cycle's pipeline is fully determined now: ID/EX always loads whatever
    // is in ID (the selects only matter if it isn't squashed), and EX/MEM and
    // MEM/WB advance every cycle, so next cycle's MEM/WB producers are
    // today's EX/MEM ones. On a load-use stall the instruction stays in ID
    // and these are simply recomputed against the advanced pipeline.
    always_comb begin

        if ((Rs1D == RdE) && RegWriteE && (Rs1D != 0))      ForwardAD = 2'b10;
        else if ((Rs1D == RdM) && RegWriteM && (Rs1D != 0)) ForwardAD = 2'b01;
        else                                                ForwardAD = 2'b00;

        if ((Rs2D == RdE) && RegWriteE && (Rs2D != 0))      ForwardBD = 2'b10;
        else if ((Rs2D == RdM) && RegWriteM && (Rs2D != 0)) ForwardBD = 2'b01;
        else                                                ForwardBD = 2'b00;

    end

    // Stall when the instruction in EX can't be forwarded from MEM next cycle,
    // because its result isn't the ALU's (ResultNotALUE): a load (data not
    // back yet), a multiply or divide (its result comes out in MEM, like load
    // data), lui (the immediate) or jal/jalr (PC+4) - those two are merged
    // with the ALU result only in MEM, ready for WB. MEM only forwards
    // ALUResultM, which would be wrong for them. Stalling one cycle makes the dependent instruction
    // pick the value up via the WB forward path instead. Don't narrow this
    // to loads only: with jal predicted at fetch (branch_predict.sv), the
    // instruction after it is its target, straight behind it.
    //
    // RdE == x0 never needs a stall: x0 reads as zero and is never forwarded.
    assign lwStall = ResultNotALUE & (RdE != 5'd0) &
                     ((Rs1D == RdE) | (Rs2D == RdE));

    // Mispredicted branches and jalr resolve in EX but redirect the PC a
    // cycle later, from MEM, keeping the redirect's fan-out off the
    // branch-compare path. Traps and mret redirect from MEM too (csr.sv):
    // RedirectM is any of them. By then three wrong-path instructions are in
    // flight: IF/ID and ID/EX are flushed here, and EXMEMregister squashes
    // the one in EX. A load-use stall raised by those wrong-path
    // instructions must not hold up the redirect, so it loses to RedirectM.
    //
    // A divide holds in EX until the divider is done (DivBusyE): IF, ID and
    // EX stall, and bubbles go into MEM while older instructions drain.
    // DivBusyE is already low for a divide being squashed by RedirectM, and
    // the hold wins over FlushE (see IDEXregister.sv).
    //
    // Memory stalls (see riscv.sv for the protocol). An instruction stall
    // only holds fetch: the PC waits, and ID gets a bubble unless it's
    // stalled anyway; a redirect still goes ahead. A data stall freezes the
    // whole pipeline - every register holds, so each value in flight,
    // forwarding sources included, is still there when the memory answers
    // - and wins over everything else.
    logic frontStall;
    assign frontStall = (lwStall | DivBusyE) & ~RedirectM;

    assign StallF = frontStall | (IMemStall & ~RedirectM) | DMemStall;
    assign StallD = frontStall | DMemStall;
    assign StallE = DivBusyE | DMemStall;
    assign StallM = DMemStall;
    assign StallW = DMemStall;
    assign FlushD = (RedirectM | (IMemStall & ~frontStall)) & ~DMemStall;
    assign FlushE = lwStall | RedirectM;
    assign FlushM = DivBusyE;

endmodule
