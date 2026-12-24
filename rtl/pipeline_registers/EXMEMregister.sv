// EX -> MEM pipeline register
module EXMEMregister #(

    parameter int XLEN = 64,
    parameter int RW   = 2    // the return-address stack's pointer

) (

    input  logic            clk,
    input  logic            clr,
    input  logic            en,       // 0 = hold: the data memory is stalling (see hazard.sv)
    input  logic            bubble,   // a divide is holding in EX: nothing enters MEM
    input  logic            redirect, // the instruction in EX is squashed (RedirectM)

    // EX stage control signals
    input  logic            RegWriteE,
    input  logic [1:0]      ResultSrcE,
    input  logic            MemWriteE,
    input  logic [2:0]      funct3E,
    input  logic            PCSrcE,     // redirect needed, resolved in EX
    input  logic            MulE,       // M extension: MEM's result comes from
    input  logic            DivE,       // the multiplier / the divider
    input  logic            ValidE,     // an instruction, not a bubble
    input  logic            CsrE,       // a CSR instruction
    input  logic            MretE,
    input  logic            FenceIE,
    input  logic            ExcE,       // an exception raised in ID or EX...
    input  logic [3:0]      ExcCauseE,  // its mcause
    input  logic            TakenE,     // a jump or taken branch: it goes on to its target
    input  logic            TargetMisE, // a jump or branch whose target is misaligned

    // MEM stage control signals
    output logic            RegWriteM,
    output logic [1:0]      ResultSrcM,
    output logic            MemWriteM,
    output logic [2:0]      funct3M,
    output logic            PCSrcM,    // redirect the PC to PCTargetM this cycle
    output logic            MulM,
    output logic            DivM,
    output logic            ValidM,
    output logic            CsrM,
    output logic            MretM,
    output logic            FenceIM,
    output logic            ExcM,
    output logic [3:0]      ExcCauseM,
    output logic            TakenM,
    output logic            TargetMisM,

    // Datapath inputs & outputs
    input  logic [XLEN-1:0] ALUResultE,
    input  logic [XLEN-1:0] WriteDataE,
    input  logic [4:0]      RdE,
    input  logic [XLEN-1:0] ImmExtE,
    input  logic [XLEN-1:0] PCPlus4E,
    input  logic [XLEN-1:0] PCTargetE,
    input  logic [RW-1:0]   rasPtrE,

    output logic [XLEN-1:0] ALUResultM,
    output logic [XLEN-1:0] WriteDataM,
    output logic [4:0]      RdM,
    output logic [XLEN-1:0] ImmExtM,
    output logic [XLEN-1:0] PCPlus4M,
    output logic [XLEN-1:0] PCTargetM,
    output logic [RW-1:0]   rasPtrM

);

    always_ff @(posedge clk) begin

        if (clr) begin

            RegWriteM  <= 1'b0;
            ResultSrcM <= 2'b0;
            MemWriteM  <= 1'b0;
            funct3M    <= 3'b0;
            PCSrcM     <= 1'b0;
            MulM       <= 1'b0;
            DivM       <= 1'b0;
            ValidM     <= 1'b0;
            CsrM       <= 1'b0;
            MretM      <= 1'b0;
            FenceIM    <= 1'b0;
            ExcM       <= 1'b0;
            ExcCauseM  <= 4'b0;
            TakenM     <= 1'b0;
            TargetMisM <= 1'b0;

            ALUResultM <= '0;
            WriteDataM <= '0;
            RdM        <= 5'b0;
            ImmExtM    <= '0;
            PCPlus4M   <= '0;
            PCTargetM  <= '0;
            rasPtrM    <= '0;

        end

        else if (en) begin

            // A wrong-path instruction (during a redirect), or one a divide
            // holds in EX, enters MEM as a bubble
            if (redirect || bubble) begin

                RegWriteM  <= 1'b0;
                MemWriteM  <= 1'b0;
                PCSrcM     <= 1'b0;
                ValidM     <= 1'b0;
                CsrM       <= 1'b0;
                MretM      <= 1'b0;
                FenceIM    <= 1'b0;
                ExcM       <= 1'b0;
                TargetMisM <= 1'b0;

            end

            else begin

                RegWriteM  <= RegWriteE;
                MemWriteM  <= MemWriteE;
                PCSrcM     <= PCSrcE;
                ValidM     <= ValidE;
                CsrM       <= CsrE;
                MretM      <= MretE;
                FenceIM    <= FenceIE;
                ExcM       <= ExcE;
                TargetMisM <= TargetMisE;

            end

            ExcCauseM <= ExcCauseE;
            TakenM    <= TakenE;

            ResultSrcM <= ResultSrcE;
            funct3M    <= funct3E;
            MulM       <= MulE;
            DivM       <= DivE;

            ALUResultM <= ALUResultE;
            WriteDataM <= WriteDataE;
            RdM        <= RdE;
            ImmExtM    <= ImmExtE;
            PCPlus4M   <= PCPlus4E;
            PCTargetM  <= PCTargetE;
            rasPtrM    <= rasPtrE;

        end

    end

endmodule // EX/MEM pipeline register
