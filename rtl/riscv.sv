module riscv #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        clr,

    // Inputs from instruction/data memory
    input  logic [31:0] RD_instr,
    input  logic [31:0] RD_data,

    // Memory ports, addressed a cycle ahead for synchronous-read (block)
    // RAMs - see datapath.sv. RD_instr must be the instruction at PCF (the
    // word at the previous cycle's IMemAddr); RD_data the word at the
    // previous cycle's DMemAddrE.
    output logic [31:0] IMemAddr,
    output logic [31:0] DMemAddrE,
    output logic        DMemWriteE,
    output logic [31:0] DMemWDataE,
    output logic [3:0]  DMemBEE,

    // Stores as they retire through MEM, and the current fetch PC - for
    // external observation, not needed to drive memory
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
    logic [1:0] ForwardAD, ForwardBD;
    logic       PCSrcM;

    logic [4:0] Rs1D, Rs2D;
    logic [4:0] RdE;
    logic [4:0] RdM;
    logic       RegWriteE, RegWriteM;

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
        .ForwardAD       ( ForwardAD       ),
        .ForwardBD       ( ForwardBD       ),

        .RD_instr        ( RD_instr        ),
        .RD_data         ( RD_data         ),

        // Outputs to instruction/data memory
        .IMemAddr        ( IMemAddr        ),
        .DMemAddrE       ( DMemAddrE       ),
        .DMemWriteE      ( DMemWriteE      ),
        .DMemWDataE      ( DMemWDataE      ),
        .DMemBEE         ( DMemBEE         ),
        .PCF             ( PCF             ),
        .ALUResultM      ( ALUResultM      ),
        .WriteDataM      ( WriteDataM      ),
        .MemWriteM       ( MemWriteM       ),
        .InstrD          ( InstrD          ),
        .byteEnable      ( byteEnable      ),

        // Outputs to the hazard unit
        .Rs1D            ( Rs1D            ),
        .Rs2D            ( Rs2D            ),
        .RegWriteE       ( RegWriteE       ),
        .PCSrcM          ( PCSrcM          ),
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
        .RdE             ( RdE             ),
        .RegWriteE       ( RegWriteE       ),
        .PCSrcM          ( PCSrcM          ),
        .ResultSrcE_zero ( ResultSrcE_zero ),
        .RdM             ( RdM             ),
        .RegWriteM       ( RegWriteM       ),

        .StallF          ( StallF          ),
        .StallD          ( StallD          ),
        .FlushD          ( FlushD          ),
        .FlushE          ( FlushE          ),
        .ForwardAD       ( ForwardAD       ),
        .ForwardBD       ( ForwardBD       )

    );

endmodule
