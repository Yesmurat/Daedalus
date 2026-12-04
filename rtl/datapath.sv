module datapath #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        clr,

    // Control signals
    input  logic        RegWriteD,
    input  logic [1:0]  ResultSrcD,
    input  logic        MemWriteD,
    input  logic        JumpD,
    input  logic        BranchD,
    input  logic [3:0]  ALUControlD,
    input  logic        ALUSrcD,
    input  logic [2:0]  ImmSrcD,
    input  logic        SrcAsrcD,
    input  logic [2:0]  funct3D,
    input  logic        jumpRegD,

    // Inputs from the hazard unit
    input  logic        StallF,
    input  logic        StallD,
    input  logic        FlushD,
    input  logic        FlushE,
    input  logic [1:0]  ForwardAD,
    input  logic [1:0]  ForwardBD,

    input  logic [31:0] RD_instr,
    input  logic [31:0] RD_data,

    // Outputs to instruction/data memory
    output logic [31:0] PCF,
    output logic [31:0] ALUResultM,
    output logic [31:0] WriteDataM,
    output logic        MemWriteM,
    output logic [31:0] InstrD,  // input to the control unit
    output logic [3:0]  byteEnable,

    // Outputs to the hazard unit
    output logic [4:0]  Rs1D,
    output logic [4:0]  Rs2D,
    output logic [4:0]  RdE,
    output logic        RegWriteE,
    output logic        PCSrcM,
    output logic        ResultSrcE_zero,
    output logic        RegWriteM,
    output logic        RegWriteW,
    output logic [4:0]  RdM,
    output logic [4:0]  RdW,

    // Outputs for external retirement/commit tracing (e.g. a golden-model
    // comparison harness) - not used by the core itself
    output logic [31:0] ResultW, // value written back to RdW
    output logic [31:0] PCPlus4W // PC of the retiring instr + 4

);

    // PC mux
    logic [31:0] PCPlus4F, PCTargetE, PCTargetM, PCF_new;

    mux2 pcmux (

        .d0 ( PCPlus4F  ),
        .d1 ( PCTargetM ),
        .s  ( PCSrcM    ),
        .y  ( PCF_new   )

    );

    // Instruction Fetch (IF) stage
    IFregister #(.RESET_VECTOR(RESET_VECTOR)) ifreg (

        .clk ( clk     ),
        .en  ( ~StallF ),
        .clr ( clr     ),
        .d   ( PCF_new ),
        .q   ( PCF     )

    );

    adder pcplus4 (

        .a ( PCF      ),
        .b ( 32'd4    ),
        .y ( PCPlus4F )

    );

    // Instruction Decode (ID) stage
    logic [31:0] PCD, PCPlus4D;
    logic [31:0] RD1, RD2;
    logic [31:0] ImmExtD;
    logic [4:0]  RdD;
    logic        validD;

    assign Rs1D = InstrD[19:15];
    assign Rs2D = InstrD[24:20];
    assign RdD  = InstrD[11:7];

    IFIDregister ifidreg (

        .clk      ( clk          ),
        .clr      ( FlushD | clr ),
        .en       ( ~StallD      ),
        .RD_instr ( RD_instr     ),
        .PCF      ( PCF          ),
        .PCPlus4F ( PCPlus4F     ),
        .InstrD   ( InstrD       ),
        .PCD      ( PCD          ),
        .PCPlus4D ( PCPlus4D     ),
        .validD   ( validD       )

    );

    // The register file reads synchronously (block RAM), so it's addressed a
    // cycle ahead: with the source fields of the instruction entering ID
    // next, which is the one on the fetch bus unless ID is stalled.
    logic [4:0] ReadA1, ReadA2;
    assign ReadA1 = StallD ? Rs1D : RD_instr[19:15];
    assign ReadA2 = StallD ? Rs2D : RD_instr[24:20];

    regfile regfile_inst (

        .clk ( clk       ),
        .we3 ( RegWriteW ),
        .ra1 ( ReadA1    ),
        .ra2 ( ReadA2    ),
        .a1  ( Rs1D      ),
        .a2  ( Rs2D      ),
        .a3  ( RdW       ),
        .wd3 ( ResultW   ),
        .rd1 ( RD1       ),
        .rd2 ( RD2       )

    );

    extend ext (

        .instr  ( InstrD  ),
        .immsrc ( ImmSrcD ),
        .immext ( ImmExtD )

    );

    // ----------------------------------------------------------------
    // Execute (EX) stage
    logic [31:0] RD1E, RD2E, PCE;
    logic [31:0] ImmExtE;
    logic [31:0] PCPlus4E;

    logic [31:0] SrcAE, SrcBE;
    logic [31:0] WriteDataE;
    logic [31:0] SrcAE_input1;
    logic [31:0] ALUResultE;

    logic [1:0] ForwardAE, ForwardBE;
    logic [1:0] ResultSrcE;
    logic       MemWriteE, JumpE, BranchE;
    logic [3:0] ALUControlE;
    logic       ALUSrcE;
    logic       SrcAsrcE;
    logic [2:0] funct3E;
    logic       branchTakenE;
    logic       jumpRegE;

    IDEXregister idexreg (

        .clk         ( clk          ),
        .clr         ( FlushE | clr ),
        .validD      ( validD       ),

        // ID stage control signals
        .RegWriteD   ( RegWriteD    ),
        .ResultSrcD  ( ResultSrcD   ),
        .MemWriteD   ( MemWriteD    ),
        .JumpD       ( JumpD        ),
        .BranchD     ( BranchD      ),
        .ALUControlD ( ALUControlD  ),
        .ALUSrcD     ( ALUSrcD      ),
        .SrcAsrcD    ( SrcAsrcD     ),
        .funct3D     ( funct3D      ),
        .jumpRegD    ( jumpRegD     ),

        // EX stage control signals
        .RegWriteE   ( RegWriteE    ),
        .ResultSrcE  ( ResultSrcE   ),
        .MemWriteE   ( MemWriteE    ),
        .JumpE       ( JumpE        ),
        .BranchE     ( BranchE      ),
        .ALUControlE ( ALUControlE  ),
        .ALUSrcE     ( ALUSrcE      ),
        .SrcAsrcE    ( SrcAsrcE     ),
        .funct3E     ( funct3E      ),
        .jumpRegE    ( jumpRegE     ),

        // Datapath inputs & outputs
        .RD1         ( RD1          ),
        .RD2         ( RD2          ),
        .PCD         ( PCD          ),
        .ForwardAD   ( ForwardAD    ),
        .ForwardBD   ( ForwardBD    ),
        .RdD         ( RdD          ),
        .ImmExtD     ( ImmExtD      ),
        .PCPlus4D    ( PCPlus4D     ),

        .RD1E        ( RD1E         ),
        .RD2E        ( RD2E         ),
        .PCE         ( PCE          ),
        .ForwardAE   ( ForwardAE    ),
        .ForwardBE   ( ForwardBE    ),
        .RdE         ( RdE          ),
        .ImmExtE     ( ImmExtE      ),
        .PCPlus4E    ( PCPlus4E     )

    );

    logic PCSrcE;
    assign PCSrcE          = (BranchE & branchTakenE) | JumpE;
    assign ResultSrcE_zero = ResultSrcE[0];

    mux3 SrcAE_input1mux (

        .d0 ( RD1E         ),
        .d1 ( ResultW      ),
        .d2 ( ALUResultM   ),
        .s  ( ForwardAE    ),
        .y  ( SrcAE_input1 )

    );

    mux2 SrcAEmux (

        .d0 ( PCE          ),
        .d1 ( SrcAE_input1 ),
        .s  ( SrcAsrcE     ),
        .y  ( SrcAE        )

    );

    mux3 WriteDataEmux (

        .d0 ( RD2E       ),
        .d1 ( ResultW    ),
        .d2 ( ALUResultM ),
        .s  ( ForwardBE  ),
        .y  ( WriteDataE )

    );

    mux2 SrcBEmux (

        .d0 ( WriteDataE ),
        .d1 ( ImmExtE    ),
        .s  ( ALUSrcE    ),
        .y  ( SrcBE      )

    );

    branch_unit bu (

        .SrcAE        ( SrcAE        ),
        .SrcBE        ( SrcBE        ),
        .funct3E      ( funct3E      ),
        .branchTakenE ( branchTakenE )

    );

    logic [31:0] adder_base;
    assign adder_base = jumpRegE ? SrcAE_input1 : PCE;

    adder add (

        .a ( adder_base ),
        .b ( ImmExtE    ),
        .y ( PCTargetE  )

    );

    alu alu (

        .d0 ( SrcAE       ),
        .d1 ( SrcBE       ),
        .s  ( ALUControlE ),
        .y  ( ALUResultE  )

    );

    // ----------------------------------------------------------------
    // Memory (MEM) stage
    logic [31:0] PCPlus4M;
    logic [2:0]  funct3M;

    logic [1:0] ResultSrcM;

    logic [1:0] byteAddrM;
    assign byteAddrM = ALUResultM[1:0];

    logic [31:0] load_data;
    logic [31:0] ImmExtM;

    EXMEMregister exmemreg (

        .clk        ( clk        ),
        .clr        ( clr        ),

        // EX stage control signals
        .RegWriteE  ( RegWriteE  ),
        .ResultSrcE ( ResultSrcE ),
        .MemWriteE  ( MemWriteE  ),
        .funct3E    ( funct3E    ),
        .PCSrcE     ( PCSrcE     ),

        // MEM stage control signals
        .RegWriteM  ( RegWriteM  ),
        .ResultSrcM ( ResultSrcM ),
        .MemWriteM  ( MemWriteM  ),
        .funct3M    ( funct3M    ),
        .PCSrcM     ( PCSrcM     ),

        // Datapath inputs & outputs
        .ALUResultE ( ALUResultE ),
        .WriteDataE ( WriteDataE ),
        .RdE        ( RdE        ),
        .ImmExtE    ( ImmExtE    ),
        .PCPlus4E   ( PCPlus4E   ),
        .PCTargetE  ( PCTargetE  ),

        .ALUResultM ( ALUResultM ),
        .WriteDataM ( WriteDataM ),
        .RdM        ( RdM        ),
        .ImmExtM    ( ImmExtM    ),
        .PCPlus4M   ( PCPlus4M   ),
        .PCTargetM  ( PCTargetM  )

    );

    always_comb begin

        byteEnable = 4'b0000;

        case (funct3M) // funct3 determines store type

            3'b000: case (byteAddrM)

                2'b00: byteEnable = 4'b0001; // enable byte 0
                2'b01: byteEnable = 4'b0010; // enable byte 1
                2'b10: byteEnable = 4'b0100; // enable byte 2
                2'b11: byteEnable = 4'b1000; // enable byte 3

                default: byteEnable = 4'b0000;

            endcase

            3'b001: byteEnable = (byteAddrM[1] == 0) ? 4'b0011  // sh, low half
                                                      : 4'b1100; // sh, high half
            3'b010: byteEnable = 4'b1111;

            default: byteEnable = 4'b0000;

        endcase

    end

    loadext loadext (

        .LoadTypeM ( funct3M   ),
        .RD_data   ( RD_data   ),
        .byteAddrM ( byteAddrM ),
        .load_data ( load_data )

    );

    // ----------------------------------------------------------------
    // Register file writeback (WB) stage
    logic [31:0] ALUResultW;
    logic [31:0] ReadDataW;
    logic [31:0] ImmExtW;
    logic [1:0]  ResultSrcW;

    MEMWBregister wbreg (

        .clk        ( clk        ),
        .clr        ( clr        ),

        // MEM stage control signals
        .RegWriteM  ( RegWriteM  ),
        .ResultSrcM ( ResultSrcM ),

        // WB stage control signals
        .RegWriteW  ( RegWriteW  ),
        .ResultSrcW ( ResultSrcW ),

        // Datapath inputs & outputs
        .ALUResultM ( ALUResultM ),
        .load_data  ( load_data  ),
        .RdM        ( RdM        ),
        .ImmExtM    ( ImmExtM    ),
        .PCPlus4M   ( PCPlus4M   ),

        .ALUResultW ( ALUResultW ),
        .ReadDataW  ( ReadDataW  ),
        .RdW        ( RdW        ),
        .ImmExtW    ( ImmExtW    ),
        .PCPlus4W   ( PCPlus4W   )

    );

    mux4 ResultWmux (

        .d0 ( ALUResultW ),
        .d1 ( ReadDataW  ),
        .d2 ( PCPlus4W   ),
        .d3 ( ImmExtW    ),
        .s  ( ResultSrcW ),
        .y  ( ResultW    )

    );

endmodule
