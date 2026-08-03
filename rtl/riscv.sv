module riscv #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        clr,

    // Inputs from instruction/data memory
    input  logic [31:0] RD_instr,
    input  logic [31:0] RD_data,

    // Outputs to instruction/data memory
    output logic [31:0] PCF,
    output logic [31:0] ALUResultM,
    output logic [31:0] WriteDataM,
    output logic        MemWriteM,
    output logic [3:0]  byteEnable,

    // Outputs for external retirement/commit tracing (e.g. a golden-model
    // comparison harness) - not used by the core itself
    output logic        RegWriteW,
    output logic [4:0]  RdW,
    output logic [31:0] ResultW,
    output logic [31:0] PCPlus4W

);

    // Control signals
    logic        RegWriteD;
    logic [1:0]  ResultSrcD;
    logic        MemWriteD;
    logic        JumpD;
    logic        BranchD;
    logic [3:0]  ALUControlD;
    logic        ALUSrcD;
    logic [2:0]  ImmSrcD;
    logic        SrcAsrcD;

    logic [31:0] InstrD;
    logic        ResultSrcE_zero;

    // Hazard unit wires
    logic       StallF;
    logic       StallD, FlushD;
    logic       FlushE;
    logic [1:0] ForwardAE, ForwardBE;
    logic       PCSrcE;

    logic [4:0] Rs1D, Rs2D;
    logic [4:0] Rs1E, Rs2E, RdE;
    logic [4:0] RdM;
    logic       RegWriteM;

    logic [2:0] funct3;
    logic       jumpRegD;

    controller c (

        .op          ( InstrD[6:0]   ),
        .funct3      ( InstrD[14:12] ),
        .funct7      ( InstrD[31:25] ),

        .RegWriteD   ( RegWriteD     ),
        .ResultSrcD  ( ResultSrcD    ),
        .MemWriteD   ( MemWriteD     ),
        .JumpD       ( JumpD         ),
        .BranchD     ( BranchD       ),
        .ALUControlD ( ALUControlD   ),
        .ALUSrcD     ( ALUSrcD       ),
        .ImmSrcD     ( ImmSrcD       ),
        .SrcAsrcD    ( SrcAsrcD      ),
        .funct3D     ( funct3        ),
        .jumpRegD    ( jumpRegD      )

    );

    datapath #(.RESET_VECTOR(RESET_VECTOR)) dp (

        .clk             ( clk             ),
        .clr             ( clr             ),

        // Control signals
        .RegWriteD       ( RegWriteD       ),
        .ResultSrcD      ( ResultSrcD      ),
        .MemWriteD       ( MemWriteD       ),
        .JumpD           ( JumpD           ),
        .BranchD         ( BranchD         ),
        .ALUControlD     ( ALUControlD     ),
        .ALUSrcD         ( ALUSrcD         ),
        .ImmSrcD         ( ImmSrcD         ),
        .SrcAsrcD        ( SrcAsrcD        ),
        .funct3D         ( funct3          ),
        .jumpRegD        ( jumpRegD        ),

        // Inputs from the hazard unit
        .StallF          ( StallF          ),
        .StallD          ( StallD          ),
        .FlushD          ( FlushD          ),
        .FlushE          ( FlushE          ),
        .ForwardAE       ( ForwardAE       ),
        .ForwardBE       ( ForwardBE       ),

        .RD_instr        ( RD_instr        ),
        .RD_data         ( RD_data         ),

        // Outputs to instruction/data memory
        .PCF             ( PCF             ),
        .ALUResultM      ( ALUResultM      ),
        .WriteDataM      ( WriteDataM      ),
        .MemWriteM       ( MemWriteM       ),
        .InstrD          ( InstrD          ),
        .byteEnable      ( byteEnable      ),

        // Outputs to the hazard unit
        .Rs1D            ( Rs1D            ),
        .Rs2D            ( Rs2D            ),
        .Rs1E            ( Rs1E            ),
        .Rs2E            ( Rs2E            ),
        .PCSrcE          ( PCSrcE          ),
        .ResultSrcE_zero ( ResultSrcE_zero ),
        .RegWriteM       ( RegWriteM       ),
        .RegWriteW       ( RegWriteW       ),
        .RdE             ( RdE             ),
        .RdM             ( RdM             ),
        .RdW             ( RdW             ),

        .ResultW         ( ResultW         ),
        .PCPlus4W        ( PCPlus4W        )

    );

    hazard hu (

        .Rs1D            ( Rs1D            ),
        .Rs2D            ( Rs2D            ),
        .Rs1E            ( Rs1E            ),
        .Rs2E            ( Rs2E            ),
        .RdE             ( RdE             ),
        .PCSrcE          ( PCSrcE          ),
        .ResultSrcE_zero ( ResultSrcE_zero ),
        .RdM             ( RdM             ),
        .RegWriteM       ( RegWriteM       ),
        .RdW             ( RdW             ),
        .RegWriteW       ( RegWriteW       ),

        .StallF          ( StallF          ),
        .StallD          ( StallD          ),
        .FlushD          ( FlushD          ),
        .FlushE          ( FlushE          ),
        .ForwardAE       ( ForwardAE       ),
        .ForwardBE       ( ForwardBE       )

    );

endmodule
