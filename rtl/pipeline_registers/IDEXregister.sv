// ID -> EX pipeline register
module IDEXregister #(

    parameter int XLEN = 64,
    parameter int RW   = 2    // the return-address stack's pointer

) (

    input  logic            clk,
    input  logic            clr,
    input  logic            en,     // 0 = hold: a divide is running in EX (see hazard.sv)
    input  logic            validD, // from IFIDregister: 0 = squash the instruction in ID

    // ID stage control signals
    input  logic            RegWriteD,
    input  logic [1:0]      ResultSrcD,
    input  logic            MemWriteD,
    input  logic            MemReadD,
    input  logic            JumpD,
    input  logic            BranchD,
    input  logic [3:0]      ALUControlD,
    input  logic            ALUSrcD,
    input  logic            SrcAsrcD,
    input  logic [2:0]      funct3D,
    input  logic            jumpRegD,
    input  logic            MulD,
    input  logic            DivD,
    input  logic            WordD,      // a W form
    input  logic            CsrD,       // a CSR instruction
    input  logic            MretD,
    input  logic            FenceID,
    input  logic            ExcD,       // an exception raised in ID...
    input  logic [3:0]      ExcCauseD,  // its mcause

    // EX stage control signals
    output logic            RegWriteE,
    output logic [1:0]      ResultSrcE,
    output logic            MemWriteE,
    output logic            MemReadE,
    output logic            JumpE,
    output logic            BranchE,
    output logic [3:0]      ALUControlE,
    output logic            ALUSrcE,
    output logic            SrcAsrcE,
    output logic [2:0]      funct3E,
    output logic            jumpRegE,
    output logic            MulE,
    output logic            DivE,
    output logic            WordE,
    output logic            ValidE,     // an instruction, not a bubble
    output logic            CsrE,
    output logic            MretE,
    output logic            FenceIE,
    output logic            ExcE,
    output logic [3:0]      ExcCauseE,

    // Datapath inputs & outputs
    input  logic [XLEN-1:0] RD1,
    input  logic [XLEN-1:0] RD2,
    input  logic [XLEN-1:0] PCD,
    input  logic [3:0]      ForwardAD,  // forwarding selects precomputed in ID,
    input  logic [3:0]      ForwardBD,  // one-hot (see datapath.sv)
    input  logic [4:0]      RdD,
    input  logic [XLEN-1:0] ImmExtD,
    input  logic [XLEN-1:0] PCPlus4D,
    input  logic            predTakenD, // IF predicted it taken (branch_predictor.sv)
    input  logic [1:0]      predCtrD,   // ... using this counter
    input  logic [XLEN-1:0] predTargetD,
    input  logic [RW-1:0]   rasPtrD,

    output logic [XLEN-1:0] RD1E,
    output logic [XLEN-1:0] RD2E,
    output logic [XLEN-1:0] PCE,
    output logic [3:0]      ForwardAE,
    output logic [3:0]      ForwardBE,
    output logic [4:0]      RdE,
    output logic [XLEN-1:0] ImmExtE,
    output logic [XLEN-1:0] PCPlus4E,
    output logic            predTakenE,
    output logic [1:0]      predCtrE,
    output logic [XLEN-1:0] predTargetE,
    output logic [RW-1:0]   rasPtrE

);

    // A bubble (clr: FlushE or reset), or an instruction flushed in ID, clears
    // only the controls with an effect - writes, jumps, branches, ResultSrc,
    // DivE; the rest loads anyway, off the flush's fan-out. While a divide
    // runs (en low) everything holds, beating a flush.
    always_ff @(posedge clk) begin

        if (!en) begin

            // hold

        end

        else if (clr || !validD) begin

            RegWriteE  <= 1'b0;
            ResultSrcE <= 2'b0;
            MemWriteE  <= 1'b0;
            MemReadE   <= 1'b0;
            JumpE      <= 1'b0;
            BranchE    <= 1'b0;
            DivE       <= 1'b0;
            ValidE     <= 1'b0;
            CsrE       <= 1'b0;
            MretE      <= 1'b0;
            FenceIE    <= 1'b0;
            ExcE       <= 1'b0;

        end

        else begin

            RegWriteE  <= RegWriteD;
            ResultSrcE <= ResultSrcD;
            MemWriteE  <= MemWriteD;
            MemReadE   <= MemReadD;
            JumpE      <= JumpD;
            BranchE    <= BranchD;
            DivE       <= DivD;
            ValidE     <= 1'b1;
            CsrE       <= CsrD;
            MretE      <= MretD;
            FenceIE    <= FenceID;
            ExcE       <= ExcD;

        end

        if (en) begin

            ALUControlE <= ALUControlD;
            ALUSrcE     <= ALUSrcD;
            SrcAsrcE    <= SrcAsrcD;
            funct3E     <= funct3D;
            jumpRegE    <= jumpRegD;

            RD1E        <= RD1;
            RD2E        <= RD2;
            PCE         <= PCD;
            ForwardAE   <= ForwardAD;
            ForwardBE   <= ForwardBD;
            RdE         <= RdD;
            ImmExtE     <= ImmExtD;
            PCPlus4E    <= PCPlus4D;
            predTakenE  <= predTakenD;
            predCtrE    <= predCtrD;
            predTargetE <= predTargetD;
            rasPtrE     <= rasPtrD;
            MulE        <= MulD;
            WordE       <= WordD;
            ExcCauseE   <= ExcCauseD;

        end

    end

endmodule // IDEXregister
