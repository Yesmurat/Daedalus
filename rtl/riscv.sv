module riscv #(

    parameter int        XLEN         = 64,
    parameter [XLEN-1:0] RESET_VECTOR = XLEN'(32'h80000000)

) (

    input  logic              clk,
    input  logic              clr,

    // Inputs from instruction/data memory
    input  logic [31:0]       RD_instr,
    input  logic              IMemFault,   // with RD_instr: the fetch was refused
    input  logic [XLEN-1:0]   RD_data,
    input  logic              DMemFault,   // with RD_data: the access was refused (a bus error)

    // Interrupts (level-sensitive) and the machine timer, for csr.sv
    input  logic              irq_software,
    input  logic              irq_timer,
    input  logic              irq_external,
    input  logic [63:0]       mtime,

    // Memory ports, addressed a cycle ahead. Instruction: IMemAddr is the next
    // PC; RD_instr is the instruction at PCF unless IMemStall, which holds
    // fetch. Data: the access in EX (DMem*E) is taken in a cycle without
    // DMemStall, and RD_data answers it in the next such cycle; DMemStall
    // freezes the pipeline. Tie both stalls low for single-cycle memories.
    // fence.i is a data-port request too (DMemFenceIE): the memory system
    // makes earlier stores visible to fetch - caches write dirty lines back
    // and drop the instruction cache's - stalling while it does; one memory
    // for both ports has nothing to do. The pipeline then refetches what
    // followed the fence.i (csr.sv). DMemFault, given with an access's
    // answer, makes it trap: a load or store access fault. IMemFault, with
    // RD_instr, makes that instruction an instruction access fault; tie it
    // low for memories that refuse nothing.
    input  logic              IMemStall,
    input  logic              DMemStall,
    output logic [XLEN-1:0]   IMemAddr,
    output logic [XLEN-1:0]   DMemAddrE,
    output logic              DMemReadE,
    output logic              DMemFenceIE,
    output logic              DMemWriteE,
    output logic [XLEN-1:0]   DMemWDataE,
    output logic [XLEN/8-1:0] DMemBEE,

    // Observation only. MemWriteM and RegWriteW pulse once per instruction,
    // though a data stall holds MEM and WB.
    output logic [XLEN-1:0]   PCF,
    output logic [XLEN-1:0]   ALUResultM,
    output logic [XLEN-1:0]   WriteDataM,
    output logic              MemWriteM,
    output logic [XLEN/8-1:0] byteEnable,

    // For retirement tracing (e.g. against Spike)
    output logic              RegWriteW,
    output logic [4:0]        RdW,
    output logic [XLEN-1:0]   ResultW,
    output logic [XLEN-1:0]   PCPlus4W

`ifdef RISCV_FORMAL
    ,
    // RISC-V Formal Interface, formal builds only (see datapath.sv, formal/)
    output logic              rvfi_valid,
    output logic [63:0]       rvfi_order,
    output logic [31:0]       rvfi_insn,
    output logic [4:0]        rvfi_rs1_addr,
    output logic [4:0]        rvfi_rs2_addr,
    output logic [XLEN-1:0]   rvfi_rs1_rdata,
    output logic [XLEN-1:0]   rvfi_rs2_rdata,
    output logic [4:0]        rvfi_rd_addr,
    output logic [XLEN-1:0]   rvfi_rd_wdata,
    output logic [XLEN-1:0]   rvfi_pc_rdata,
    output logic [XLEN-1:0]   rvfi_pc_wdata,
    output logic [XLEN-1:0]   rvfi_mem_addr,
    output logic [XLEN/8-1:0] rvfi_mem_rmask,
    output logic [XLEN/8-1:0] rvfi_mem_wmask,
    output logic [XLEN-1:0]   rvfi_mem_rdata,
    output logic [XLEN-1:0]   rvfi_mem_wdata,
    output logic              rvfi_trap,
    output logic              rvfi_intr,
    output logic [XLEN-1:0]   rvfi_csr_mstatus_rmask, rvfi_csr_mstatus_wmask, rvfi_csr_mstatus_rdata, rvfi_csr_mstatus_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mie_rmask, rvfi_csr_mie_wmask, rvfi_csr_mie_rdata, rvfi_csr_mie_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mtvec_rmask, rvfi_csr_mtvec_wmask, rvfi_csr_mtvec_rdata, rvfi_csr_mtvec_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mscratch_rmask, rvfi_csr_mscratch_wmask, rvfi_csr_mscratch_rdata, rvfi_csr_mscratch_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mepc_rmask, rvfi_csr_mepc_wmask, rvfi_csr_mepc_rdata, rvfi_csr_mepc_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mcause_rmask, rvfi_csr_mcause_wmask, rvfi_csr_mcause_rdata, rvfi_csr_mcause_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mtval_rmask, rvfi_csr_mtval_wmask, rvfi_csr_mtval_rdata, rvfi_csr_mtval_wdata,
    output logic [XLEN-1:0]   rvfi_csr_mip_rmask, rvfi_csr_mip_wmask, rvfi_csr_mip_rdata, rvfi_csr_mip_wdata,
    output logic [63:0]       rvfi_csr_mcycle_rmask, rvfi_csr_mcycle_wmask, rvfi_csr_mcycle_rdata, rvfi_csr_mcycle_wdata,
    output logic [63:0]       rvfi_csr_minstret_rmask, rvfi_csr_minstret_wmask, rvfi_csr_minstret_rdata, rvfi_csr_minstret_wdata
`endif

);

    if (XLEN != 64) begin : g_xlen
        $error("riscv: XLEN is 64 (RV64IM; RV32 is at the rv32-final tag)");
    end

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
    logic       RedirectM;

    // The strobes before they're masked for reporting (see the ports above)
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
    logic       CsrD, EcallD, EbreakD, MretD, FenceID, IllegalD, WordD;
    logic       StallE, StallM, StallW, FlushM, BusyE;

    controller c (

        .instr       ( InstrD        ),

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
        .DivD        ( DivD          ),
        .CsrD        ( CsrD          ),
        .EcallD      ( EcallD        ),
        .EbreakD     ( EbreakD       ),
        .MretD       ( MretD         ),
        .FenceID     ( FenceID       ),
        .IllegalD    ( IllegalD      ),
        .WordD       ( WordD         )

    );

    datapath #(.XLEN(XLEN), .RESET_VECTOR(RESET_VECTOR)) dp (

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
        .CsrD            ( CsrD            ),
        .EcallD          ( EcallD          ),
        .EbreakD         ( EbreakD         ),
        .MretD           ( MretD           ),
        .FenceID         ( FenceID         ),
        .IllegalD        ( IllegalD        ),
        .WordD           ( WordD           ),
        .irq_software    ( irq_software    ),
        .irq_timer       ( irq_timer       ),
        .irq_external    ( irq_external    ),
        .mtime           ( mtime           ),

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
        .IMemFault       ( IMemFault       ),
        .RD_data         ( RD_data         ),
        .DMemFault       ( DMemFault       ),

        // Outputs to instruction/data memory
        .IMemAddr        ( IMemAddr        ),
        .DMemAddrE       ( DMemAddrE       ),
        .DMemReadE       ( DMemReadE       ),
        .DMemFenceIE     ( DMemFenceIE     ),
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
        .RedirectM       ( RedirectM       ),
        .ResultNotALUE   ( ResultNotALUE   ),
        .BusyE           ( BusyE           ),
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
        .rvfi_mem_wdata  ( rvfi_mem_wdata  ),
        .rvfi_trap       ( rvfi_trap       ),
        .rvfi_intr       ( rvfi_intr       ),
        .rvfi_csr_mstatus_rmask ( rvfi_csr_mstatus_rmask ), .rvfi_csr_mstatus_wmask ( rvfi_csr_mstatus_wmask ),
        .rvfi_csr_mstatus_rdata ( rvfi_csr_mstatus_rdata ), .rvfi_csr_mstatus_wdata ( rvfi_csr_mstatus_wdata ),
        .rvfi_csr_mie_rmask ( rvfi_csr_mie_rmask ), .rvfi_csr_mie_wmask ( rvfi_csr_mie_wmask ),
        .rvfi_csr_mie_rdata ( rvfi_csr_mie_rdata ), .rvfi_csr_mie_wdata ( rvfi_csr_mie_wdata ),
        .rvfi_csr_mtvec_rmask ( rvfi_csr_mtvec_rmask ), .rvfi_csr_mtvec_wmask ( rvfi_csr_mtvec_wmask ),
        .rvfi_csr_mtvec_rdata ( rvfi_csr_mtvec_rdata ), .rvfi_csr_mtvec_wdata ( rvfi_csr_mtvec_wdata ),
        .rvfi_csr_mscratch_rmask ( rvfi_csr_mscratch_rmask ), .rvfi_csr_mscratch_wmask ( rvfi_csr_mscratch_wmask ),
        .rvfi_csr_mscratch_rdata ( rvfi_csr_mscratch_rdata ), .rvfi_csr_mscratch_wdata ( rvfi_csr_mscratch_wdata ),
        .rvfi_csr_mepc_rmask ( rvfi_csr_mepc_rmask ), .rvfi_csr_mepc_wmask ( rvfi_csr_mepc_wmask ),
        .rvfi_csr_mepc_rdata ( rvfi_csr_mepc_rdata ), .rvfi_csr_mepc_wdata ( rvfi_csr_mepc_wdata ),
        .rvfi_csr_mcause_rmask ( rvfi_csr_mcause_rmask ), .rvfi_csr_mcause_wmask ( rvfi_csr_mcause_wmask ),
        .rvfi_csr_mcause_rdata ( rvfi_csr_mcause_rdata ), .rvfi_csr_mcause_wdata ( rvfi_csr_mcause_wdata ),
        .rvfi_csr_mtval_rmask ( rvfi_csr_mtval_rmask ), .rvfi_csr_mtval_wmask ( rvfi_csr_mtval_wmask ),
        .rvfi_csr_mtval_rdata ( rvfi_csr_mtval_rdata ), .rvfi_csr_mtval_wdata ( rvfi_csr_mtval_wdata ),
        .rvfi_csr_mip_rmask ( rvfi_csr_mip_rmask ), .rvfi_csr_mip_wmask ( rvfi_csr_mip_wmask ),
        .rvfi_csr_mip_rdata ( rvfi_csr_mip_rdata ), .rvfi_csr_mip_wdata ( rvfi_csr_mip_wdata ),
        .rvfi_csr_mcycle_rmask ( rvfi_csr_mcycle_rmask ), .rvfi_csr_mcycle_wmask ( rvfi_csr_mcycle_wmask ),
        .rvfi_csr_mcycle_rdata ( rvfi_csr_mcycle_rdata ), .rvfi_csr_mcycle_wdata ( rvfi_csr_mcycle_wdata ),
        .rvfi_csr_minstret_rmask ( rvfi_csr_minstret_rmask ), .rvfi_csr_minstret_wmask ( rvfi_csr_minstret_wmask ),
        .rvfi_csr_minstret_rdata ( rvfi_csr_minstret_rdata ), .rvfi_csr_minstret_wdata ( rvfi_csr_minstret_wdata )
`endif

    );

    hazard hu (

        .Rs1D            ( Rs1D            ),
        .Rs2D            ( Rs2D            ),
        .RdE             ( RdE             ),
        .RegWriteE       ( RegWriteE       ),
        .RedirectM       ( RedirectM       ),
        .ResultNotALUE   ( ResultNotALUE   ),
        .RdM             ( RdM             ),
        .RegWriteM       ( RegWriteM       ),
        .BusyE           ( BusyE           ),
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
