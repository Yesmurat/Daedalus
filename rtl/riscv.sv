module riscv #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        clr,

    // Inputs from instruction/data memory
    input  logic [31:0] RD_instr,
    input  logic [31:0] RD_data,

    // Memory ports, addressed a cycle ahead for synchronous-read (block)
    // RAMs - see datapath.sv - with a stall from each memory for when it
    // can't answer in a cycle (a cache miss, slow memory):
    //
    // - Instruction port: every cycle the core gives IMemAddr, the PC it
    //   will fetch next; RD_instr must be the instruction at PCF, unless
    //   IMemStall is high, which holds fetch until it is.
    // - Data port: every cycle the core gives the access in EX (DMemReadE,
    //   DMemWriteE, DMemAddrE, DMemWDataE, DMemBEE). The memory takes it in a
    //   cycle where DMemStall is low; RD_data in the next such cycle is the
    //   answer. DMemStall high says the access in MEM isn't done: the whole
    //   pipeline freezes, and the access in EX is held and not taken.
    //
    // Tie both stalls low for single-cycle memories.
    input  logic        IMemStall,
    input  logic        DMemStall,
    output logic [31:0] IMemAddr,
    output logic [31:0] DMemAddrE,
    output logic        DMemReadE,
    output logic        DMemWriteE,
    output logic [31:0] DMemWDataE,
    output logic [3:0]  DMemBEE,

    // Stores as they retire through MEM, and the current fetch PC - for
    // external observation, not needed to drive memory. MemWriteM and
    // RegWriteW below are raised once per instruction, in the cycle it moves
    // on: a data stall holds MEM and WB, and would otherwise repeat them.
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

`ifdef RISCV_FORMAL
    ,
    // RISC-V Formal Interface, formal builds only (see datapath.sv, formal/)
    output logic        rvfi_valid,
    output logic [63:0] rvfi_order,
    output logic [31:0] rvfi_insn,
    output logic [4:0]  rvfi_rs1_addr,
    output logic [4:0]  rvfi_rs2_addr,
    output logic [31:0] rvfi_rs1_rdata,
    output logic [31:0] rvfi_rs2_rdata,
    output logic [4:0]  rvfi_rd_addr,
    output logic [31:0] rvfi_rd_wdata,
    output logic [31:0] rvfi_pc_rdata,
    output logic [31:0] rvfi_pc_wdata,
    output logic [31:0] rvfi_mem_addr,
    output logic [3:0]  rvfi_mem_rmask,
    output logic [3:0]  rvfi_mem_wmask,
    output logic [31:0] rvfi_mem_rdata,
    output logic [31:0] rvfi_mem_wdata
`endif

);

    // Control signals
    logic        RegWriteD;
    logic [1:0]  ResultSrcD;
    logic        MemWriteD;
    logic        MemReadD;
    logic        JumpD;
    logic        BranchD;
    logic [3:0]  ALUControlD;
    logic        ALUSrcD;
    logic [2:0]  ImmSrcD;
    logic        SrcAsrcD;

    logic [31:0] InstrD;
    logic        ResultNotALUE;

    // Hazard unit wires
    logic       StallF;
    logic       StallD, FlushD;
    logic       FlushE;
    logic [1:0] ForwardAD, ForwardBD;
    logic       PCSrcM;

    // The datapath's store and writeback strobes, before they're reported
    // (see the ports above)
    logic       MemWriteMi, RegWriteWi;
    assign MemWriteM = MemWriteMi & ~DMemStall;
    assign RegWriteW = RegWriteWi & ~StallW;

    logic [4:0] Rs1D, Rs2D;
    logic [4:0] RdE;
    logic [4:0] RdM;
    logic       RegWriteE, RegWriteM;

    logic [2:0] funct3;
    logic       jumpRegD;
    logic       MulD, DivD;
    logic       StallE, StallM, StallW, FlushM, DivBusyE;

    controller c (

        .op          ( InstrD[6:0]   ),
        .funct3      ( InstrD[14:12] ),
        .funct7      ( InstrD[31:25] ),

        .RegWriteD   ( RegWriteD     ),
        .ResultSrcD  ( ResultSrcD    ),
        .MemWriteD   ( MemWriteD     ),
        .MemReadD    ( MemReadD      ),
        .JumpD       ( JumpD         ),
        .BranchD     ( BranchD       ),
        .ALUControlD ( ALUControlD   ),
        .ALUSrcD     ( ALUSrcD       ),
        .ImmSrcD     ( ImmSrcD       ),
        .SrcAsrcD    ( SrcAsrcD      ),
        .funct3D     ( funct3        ),
        .jumpRegD    ( jumpRegD      ),
        .MulD        ( MulD          ),
        .DivD        ( DivD          )

    );

    datapath #(.RESET_VECTOR(RESET_VECTOR)) dp (

        .clk             ( clk             ),
        .clr             ( clr             ),

        // Control signals
        .RegWriteD       ( RegWriteD       ),
        .ResultSrcD      ( ResultSrcD      ),
        .MemWriteD       ( MemWriteD       ),
        .MemReadD        ( MemReadD        ),
        .JumpD           ( JumpD           ),
        .BranchD         ( BranchD         ),
        .ALUControlD     ( ALUControlD     ),
        .ALUSrcD         ( ALUSrcD         ),
        .ImmSrcD         ( ImmSrcD         ),
        .SrcAsrcD        ( SrcAsrcD        ),
        .funct3D         ( funct3          ),
        .jumpRegD        ( jumpRegD        ),
        .MulD            ( MulD            ),
        .DivD            ( DivD            ),

        // Inputs from the hazard unit
        .StallF          ( StallF          ),
        .StallD          ( StallD          ),
        .StallE          ( StallE          ),
        .StallM          ( StallM          ),
        .StallW          ( StallW          ),
        .DMemStall       ( DMemStall       ),
        .FlushD          ( FlushD          ),
        .FlushE          ( FlushE          ),
        .FlushM          ( FlushM          ),
        .ForwardAD       ( ForwardAD       ),
        .ForwardBD       ( ForwardBD       ),

        .RD_instr        ( RD_instr        ),
        .RD_data         ( RD_data         ),

        // Outputs to instruction/data memory
        .IMemAddr        ( IMemAddr        ),
        .DMemAddrE       ( DMemAddrE       ),
        .DMemReadE       ( DMemReadE       ),
        .DMemWriteE      ( DMemWriteE      ),
        .DMemWDataE      ( DMemWDataE      ),
        .DMemBEE         ( DMemBEE         ),
        .PCF             ( PCF             ),
        .ALUResultM      ( ALUResultM      ),
        .WriteDataM      ( WriteDataM      ),
        .MemWriteM       ( MemWriteMi      ),
        .InstrD          ( InstrD          ),
        .byteEnable      ( byteEnable      ),

        // Outputs to the hazard unit
        .Rs1D            ( Rs1D            ),
        .Rs2D            ( Rs2D            ),
        .RegWriteE       ( RegWriteE       ),
        .PCSrcM          ( PCSrcM          ),
        .ResultNotALUE   ( ResultNotALUE   ),
        .DivBusyE        ( DivBusyE        ),
        .RegWriteM       ( RegWriteM       ),
        .RegWriteW       ( RegWriteWi      ),
        .RdE             ( RdE             ),
        .RdM             ( RdM             ),
        .RdW             ( RdW             ),

        .ResultW         ( ResultW         ),
        .PCPlus4W        ( PCPlus4W        )

`ifdef RISCV_FORMAL
        ,
        .rvfi_valid      ( rvfi_valid      ),
        .rvfi_order      ( rvfi_order      ),
        .rvfi_insn       ( rvfi_insn       ),
        .rvfi_rs1_addr   ( rvfi_rs1_addr   ),
        .rvfi_rs2_addr   ( rvfi_rs2_addr   ),
        .rvfi_rs1_rdata  ( rvfi_rs1_rdata  ),
        .rvfi_rs2_rdata  ( rvfi_rs2_rdata  ),
        .rvfi_rd_addr    ( rvfi_rd_addr    ),
        .rvfi_rd_wdata   ( rvfi_rd_wdata   ),
        .rvfi_pc_rdata   ( rvfi_pc_rdata   ),
        .rvfi_pc_wdata   ( rvfi_pc_wdata   ),
        .rvfi_mem_addr   ( rvfi_mem_addr   ),
        .rvfi_mem_rmask  ( rvfi_mem_rmask  ),
        .rvfi_mem_wmask  ( rvfi_mem_wmask  ),
        .rvfi_mem_rdata  ( rvfi_mem_rdata  ),
        .rvfi_mem_wdata  ( rvfi_mem_wdata  )
`endif

    );

    hazard hu (

        .Rs1D            ( Rs1D            ),
        .Rs2D            ( Rs2D            ),
        .RdE             ( RdE             ),
        .RegWriteE       ( RegWriteE       ),
        .PCSrcM          ( PCSrcM          ),
        .ResultNotALUE   ( ResultNotALUE   ),
        .RdM             ( RdM             ),
        .RegWriteM       ( RegWriteM       ),
        .DivBusyE        ( DivBusyE        ),
        .IMemStall       ( IMemStall       ),
        .DMemStall       ( DMemStall       ),

        .StallF          ( StallF          ),
        .StallD          ( StallD          ),
        .StallE          ( StallE          ),
        .StallM          ( StallM          ),
        .StallW          ( StallW          ),
        .FlushD          ( FlushD          ),
        .FlushE          ( FlushE          ),
        .FlushM          ( FlushM          ),
        .ForwardAD       ( ForwardAD       ),
        .ForwardBD       ( ForwardBD       )

    );

endmodule
