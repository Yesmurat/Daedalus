/*
The pipeline's five stages and their registers: fetch with branch
prediction, decode and the register file, execute (ALU, multiplier,
divider, branches), memory (load extension, CSRs and traps) and
writeback, with forwarding.
*/
module datapath #(

    parameter int        XLEN         = 64,
    parameter [XLEN-1:0] RESET_VECTOR = XLEN'(32'h80000000)

) (

    input  logic              clk,
    input  logic              clr,

    // Control signals
    input  logic              RegWriteD,
    input  logic [1:0]        ResultSrcD,
    input  logic              MemWriteD,
    input  logic              MemReadD,
    input  logic              JumpD,
    input  logic              BranchD,
    input  logic [3:0]        ALUControlD,
    input  logic              ALUSrcD,
    input  logic [2:0]        ImmSrcD,
    input  logic              SrcAsrcD,
    input  logic [2:0]        funct3D,
    input  logic              jumpRegD,
    input  logic              MulD,
    input  logic              DivD,
    input  logic              CsrD,
    input  logic              EcallD,
    input  logic              EbreakD,
    input  logic              MretD,
    input  logic              FenceID,
    input  logic              IllegalD,
    input  logic              WordD,

    // Inputs from the hazard unit
    input  logic              StallF,
    input  logic              StallD,
    input  logic              StallE,
    input  logic              StallM,
    input  logic              StallW,
    input  logic              DMemStall,  // the data access in MEM isn't done (freezes the units too)
    input  logic              FlushD,
    input  logic              FlushE,
    input  logic              FlushM,
    input  logic [1:0]        ForwardAD,
    input  logic [1:0]        ForwardBD,

    input  logic [31:0]       RD_instr,
    input  logic              IMemFault,  // the fetch was refused: an instruction access fault
    input  logic [XLEN-1:0]   RD_data,
    input  logic              DMemFault,  // the access in MEM was refused: it traps

    // Interrupt lines (mip) and the SoC's timer (the time CSR)
    input  logic              irq_software,
    input  logic              irq_timer,
    input  logic              irq_external,
    input  logic [63:0]       mtime,

    // Memory ports, a cycle ahead: the next PC, and the access in EX. A store
    // from EX is safe: only RedirectM, from flops, can still cancel it.
    output logic [XLEN-1:0]   IMemAddr,
    output logic [XLEN-1:0]   DMemAddrE,
    output logic              DMemWriteE,
    output logic              DMemReadE,
    output logic              DMemFenceIE, // fence.i: the memory system makes stores visible to fetch
    output logic [XLEN-1:0]   DMemWDataE,  // store data in its low bits (see the memory)
    output logic [XLEN/8-1:0] DMemBEE,

    output logic [XLEN-1:0]   PCF,
    output logic [31:0]       InstrD,  // input to the control unit

    // The same stores, a cycle later, as they retire through MEM - for
    // external observation (the testbench watches these), not memory
    output logic [XLEN-1:0]   ALUResultM,
    output logic [XLEN-1:0]   WriteDataM,
    output logic              MemWriteM,
    output logic [XLEN/8-1:0] byteEnable,

    // Outputs to the hazard unit
    output logic [4:0]        Rs1D,
    output logic [4:0]        Rs2D,
    output logic [4:0]        RdE,
    output logic              RegWriteE,
    output logic              RedirectM,  // fetch is redirected from MEM (see csr.sv)
    output logic              ResultNotALUE,
    output logic              BusyE,      // a divide or multiply isn't done
    output logic              RegWriteM,
    output logic              RegWriteW,
    output logic [4:0]        RdM,
    output logic [4:0]        RdW,

    // Outputs for external retirement/commit tracing (e.g. a golden-model
    // comparison harness) - not used by the core itself
    output logic [XLEN-1:0]   ResultW, // value written back to RdW
    output logic [XLEN-1:0]   PCPlus4W // PC of the retiring instr + 4

`ifdef RISCV_FORMAL
    ,
    // RISC-V Formal Interface (riscv-formal's RVFI), formal builds only:
    // each instruction as it retires from WB - see the end of this module.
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

    localparam int BOFF      = $clog2(XLEN / 8); // byte-in-word address bits
    localparam int RAS_DEPTH = 4;                // return addresses (branch_predictor.sv)
    localparam int RW        = $clog2(RAS_DEPTH);

    // A store's byte lanes, from its width (funct3) and address
    function automatic logic [XLEN/8-1:0] store_byte_enable(input logic [2:0]      funct3,
                                                            input logic [BOFF-1:0] byte_addr);
        logic [BOFF-1:0] half, word;
        half    = byte_addr;
        half[0] = 1'b0;
        word    = byte_addr;
        word[1:0] = 2'b00;
        case (funct3)
            3'b000:  store_byte_enable = (XLEN/8)'(1)  << byte_addr;           // sb
            3'b001:  store_byte_enable = (XLEN/8)'(3)  << half;                // sh
            3'b010:  store_byte_enable = (XLEN/8)'(15) << word;                // sw
            3'b011:  store_byte_enable = '1;                                   // sd
            default: store_byte_enable = '0;
        endcase
    endfunction

    // Forwarding, one-hot: register file, MEM's ALU result, or WB's two
    // results (MemResult or ExecResult, told apart by ResultSrcM), so EX picks
    // an operand from registers with one AND-OR level.
    function automatic logic [3:0] fwd_onehot(input logic [1:0] sel,
                                              input logic [1:0] result_src_m);
        logic from_wb_mem;
        from_wb_mem = (result_src_m == 2'b01);
        fwd_onehot  = {sel == 2'b01 &&  from_wb_mem,
                       sel == 2'b01 && !from_wb_mem,
                       sel == 2'b10,
                       sel == 2'b00};
    endfunction

    function automatic logic [XLEN-1:0] forward(input logic [3:0]  sel,
                                                input logic [XLEN-1:0] rf, mem, wb_exec, wb_mem);
        forward = ({XLEN{sel[0]}} & rf)      | ({XLEN{sel[1]}} & mem) |
                  ({XLEN{sel[2]}} & wb_exec) | ({XLEN{sel[3]}} & wb_mem);
    endfunction

    // The forwarding sources and the selects' input, from later stages
    logic [1:0]      ResultSrcM;
    logic [XLEN-1:0] ExecResultW, MemResultW;

    // PC mux: PC+4 or a predicted-taken target, unless RedirectM overrides
    logic [XLEN-1:0] PCPlus4F, PCTargetE, PCTargetM, PCF_new;
    logic            predTakenF;
    logic [XLEN-1:0] predTargetF, PCNextF;
    logic [1:0]      predCtrF;

    // Its updates come from EX (signals declared there).
    logic            BranchE, branchTakenE;
    logic [XLEN-1:0] PCE, ImmExtE;
    logic [1:0]      predCtrE;
    logic [XLEN-1:0] predTargetD, predTargetE;
    logic [RW-1:0]   rasPtrF, rasPtrD, rasPtrE, rasPtrM;
    logic            FlushedF; // fetch's instruction doesn't go on to ID

    branch_predictor #(.XLEN(XLEN), .RAS_DEPTH(RAS_DEPTH), .RESET_VECTOR(RESET_VECTOR)) bp (

        .clk             ( clk                  ),
        .rst             ( clr                  ),
        .fetch_addr      ( IMemAddr             ),
        .instr           ( RD_instr             ),
        .pc              ( PCF                  ),
        .taken           ( predTakenF           ),
        .target          ( predTargetF          ),
        .counter         ( predCtrF             ),
        .advance         ( ~FlushedF            ),
        .pc_plus4        ( PCPlus4F             ),
        .ras_ptr         ( rasPtrF              ),
        .restore         ( RedirectM            ),
        .restore_ptr     ( rasPtrM              ),
        .update          ( BranchE & ~RedirectM ),
        .update_pc       ( PCE                  ),
        .update_backward ( ImmExtE[XLEN-1]      ),
        .update_taken    ( branchTakenE         ),
        .update_counter  ( predCtrE             )

    );

    mux2 #(.XLEN(XLEN)) prednextmux (

        .d0 ( PCPlus4F    ),
        .d1 ( predTargetF ),
        .s  ( predTakenF  ),
        .y  ( PCNextF     )

    );

    mux2 #(.XLEN(XLEN)) pcmux (

        .d0 ( PCNextF         ),
        .d1 ( RedirectTargetM ),
        .s  ( RedirectM       ),
        .y  ( PCF_new         )

    );

    assign FlushedF = StallD | FlushD;

    // What PCF will hold next, so a synchronous read is ready when it does
    assign IMemAddr = clr ? RESET_VECTOR : (StallF ? PCF : PCF_new);

    // Instruction Fetch (IF) stage
    IFregister #(.XLEN(XLEN), .RESET_VECTOR(RESET_VECTOR)) ifreg (

        .clk ( clk     ),
        .en  ( ~StallF ),
        .clr ( clr     ),
        .d   ( PCF_new ),
        .q   ( PCF     )

    );

    adder #(.XLEN(XLEN)) pcplus4 (

        .a ( PCF      ),
        .b ( XLEN'(4) ),
        .y ( PCPlus4F )

    );

    // Instruction Decode (ID) stage
    logic [XLEN-1:0] PCD, PCPlus4D;
    logic [XLEN-1:0] RD1, RD2;
    logic [XLEN-1:0] ImmExtD;
    logic [4:0]      RdD;
    logic            validD;
    logic            FaultD;    // its fetch was refused; InstrD is zero, an illegal encoding
    logic            predTakenD;
    logic [1:0]      predCtrD;

    assign Rs1D = InstrD[19:15];
    assign Rs2D = InstrD[24:20];
    assign RdD  = InstrD[11:7];

    // A CSR instruction naming no CSR, or writing a read-only one
    logic badCsrD, csrIllegalD;

    csr_check csrcheck (

        .addr     ( InstrD[31:20] ),
        .op       ( funct3D[1:0]  ),
        .src_zero ( Rs1D == 5'd0  ), // rs1, or zimm
        .illegal  ( badCsrD       )

    );

    assign csrIllegalD = CsrD & badCsrD;

    IFIDregister #(.XLEN(XLEN), .RW(RW)) ifidreg (

        .clk         ( clk          ),
        .clr         ( FlushD | clr ),
        .en          ( ~StallD      ),
        .RD_instr    ( RD_instr     ),
        .IMemFault   ( IMemFault    ),
        .PCF         ( PCF          ),
        .PCPlus4F    ( PCPlus4F     ),
        .predTakenF  ( predTakenF   ),
        .predCtrF    ( predCtrF     ),
        .predTargetF ( predTargetF  ),
        .rasPtrF     ( rasPtrF      ),
        .InstrD      ( InstrD       ),
        .FaultD      ( FaultD       ),
        .PCD         ( PCD          ),
        .PCPlus4D    ( PCPlus4D     ),
        .predTakenD  ( predTakenD   ),
        .predCtrD    ( predCtrD     ),
        .predTargetD ( predTargetD  ),
        .rasPtrD     ( rasPtrD      ),
        .validD      ( validD       )

    );

    regfile #(.XLEN(XLEN)) regfile_inst (

        .clk ( clk       ),
        .we3 ( RegWriteW ),
        .a1  ( Rs1D      ),
        .a2  ( Rs2D      ),
        .a3  ( RdW       ),
        .wd3 ( ResultW   ),
        .rd1 ( RD1       ),
        .rd2 ( RD2       )

    );

    extend #(.XLEN(XLEN)) ext (

        .instr  ( InstrD  ),
        .immsrc ( ImmSrcD ),
        .immext ( ImmExtD )

    );

    // ----------------------------------------------------------------
    // Execute (EX) stage
    logic [XLEN-1:0] RD1E, RD2E;
    logic [XLEN-1:0] PCPlus4E;

    logic [XLEN-1:0] SrcAE, SrcBE;
    logic [XLEN-1:0] WriteDataE;
    logic [XLEN-1:0] SrcAE_input1;
    logic [XLEN-1:0] ALUResultE;

    logic [3:0] ForwardAE, ForwardBE;
    logic [1:0] ResultSrcE;
    logic       MemWriteE, MemReadE, JumpE;
    logic [3:0] ALUControlE;
    logic       ALUSrcE;
    logic       SrcAsrcE;
    logic [2:0] funct3E;
    logic       jumpRegE;
    logic       predTakenE;
    logic       MulE, DivE, WordE;
    logic       ValidE, CsrE, MretE, FenceIE, ExcE;
    logic [3:0] ExcCauseE;

    IDEXregister #(.XLEN(XLEN), .RW(RW)) idexreg (

        .clk         ( clk           ),
        .clr         ( FlushE | clr  ),
        .en          ( ~StallE | clr ), // reset beats a hold
        .validD      ( validD        ),

        // ID stage control signals
        .RegWriteD   ( RegWriteD   ),
        .ResultSrcD  ( ResultSrcD  ),
        .MemWriteD   ( MemWriteD   ),
        .MemReadD    ( MemReadD    ),
        .JumpD       ( JumpD       ),
        .BranchD     ( BranchD     ),
        .ALUControlD ( ALUControlD ),
        .ALUSrcD     ( ALUSrcD     ),
        .SrcAsrcD    ( SrcAsrcD    ),
        .funct3D     ( funct3D     ),
        .jumpRegD    ( jumpRegD    ),
        .MulD        ( MulD        ),
        .DivD        ( DivD        ),
        .WordD       ( WordD       ),
        .CsrD        ( CsrD        ),
        .MretD       ( MretD       ),
        .FenceID     ( FenceID     ),
        .ExcD        ( IllegalD | csrIllegalD | EcallD | EbreakD ), // a refused fetch's zero word is illegal
        .ExcCauseD   ( FaultD ? 4'd1 : (IllegalD | csrIllegalD) ? 4'd2 : EbreakD ? 4'd3 : 4'd11 ),

        // EX stage control signals
        .RegWriteE   ( RegWriteE   ),
        .ResultSrcE  ( ResultSrcE  ),
        .MemWriteE   ( MemWriteE   ),
        .MemReadE    ( MemReadE    ),
        .JumpE       ( JumpE       ),
        .BranchE     ( BranchE     ),
        .ALUControlE ( ALUControlE ),
        .ALUSrcE     ( ALUSrcE     ),
        .SrcAsrcE    ( SrcAsrcE    ),
        .funct3E     ( funct3E     ),
        .jumpRegE    ( jumpRegE    ),
        .MulE        ( MulE        ),
        .DivE        ( DivE        ),
        .WordE       ( WordE       ),
        .ValidE      ( ValidE      ),
        .CsrE        ( CsrE        ),
        .MretE       ( MretE       ),
        .FenceIE     ( FenceIE     ),
        .ExcE        ( ExcE        ),
        .ExcCauseE   ( ExcCauseE   ),

        // Datapath inputs & outputs
        .RD1         ( RD1                               ),
        .RD2         ( RD2                               ),
        .PCD         ( PCD                               ),
        .ForwardAD   ( fwd_onehot(ForwardAD, ResultSrcM) ),
        .ForwardBD   ( fwd_onehot(ForwardBD, ResultSrcM) ),
        .RdD         ( RdD                               ),
        .ImmExtD     ( ImmExtD                           ),
        .PCPlus4D    ( PCPlus4D                          ),
        .predTakenD  ( predTakenD                        ),
        .predCtrD    ( predCtrD                          ),
        .predTargetD ( predTargetD                       ),
        .rasPtrD     ( rasPtrD                           ),

        .RD1E        ( RD1E        ),
        .RD2E        ( RD2E        ),
        .PCE         ( PCE         ),
        .ForwardAE   ( ForwardAE   ),
        .ForwardBE   ( ForwardBE   ),
        .RdE         ( RdE         ),
        .ImmExtE     ( ImmExtE     ),
        .PCPlus4E    ( PCPlus4E    ),
        .predTakenE  ( predTakenE  ),
        .predCtrE    ( predCtrE    ),
        .predTargetE ( predTargetE ),
        .rasPtrE     ( rasPtrE     )

    );

    // Redirect from MEM: a mispredicted branch (to its target or PC+4), or a
    // jalr that wasn't a return correctly predicted - predicted only with a
    // zero offset, so rs1 is the target. The target is picked here, after the
    // compare: it routes faster.
    logic            PCSrcE, PCSrcM;
    logic [XLEN-1:0] RedirectE;
    assign PCSrcE    = (BranchE & (branchTakenE ^ predTakenE)) |
                       (JumpE & jumpRegE & ~(predTakenE & (SrcAE_input1 == predTargetE)));
    assign RedirectE = (BranchE & ~branchTakenE) ? PCPlus4E : PCTargetE;

    // Misaligned accesses (no memory access) and jump targets (a trap only if
    // taken, decided in MEM). Only the low two bits matter, added on their own.
    logic            TakenE, misalignedE, targetMisE, ExcOutE;
    logic [BOFF-1:0] addr_lo;
    logic [1:0]      target_lo;
    logic [3:0]      ExcCauseOutE;

    assign TakenE        = JumpE | (BranchE & branchTakenE);
    assign addr_lo       = SrcAE_input1[BOFF-1:0] + ImmExtE[BOFF-1:0];
    assign target_lo     = (jumpRegE ? SrcAE_input1[1:0] : PCE[1:0]) + ImmExtE[1:0];
    assign misalignedE   = (MemReadE | MemWriteE) &
                           ((funct3E[1:0] == 2'b01 && addr_lo[0]) ||
                            (funct3E[1:0] == 2'b10 && addr_lo[1:0] != 2'b00) ||
                            (funct3E[1:0] == 2'b11 && addr_lo != '0));
    assign targetMisE    = (JumpE | BranchE) & target_lo[1];
    assign ExcOutE       = ExcE | misalignedE;
    assign ExcCauseOutE  = ExcE ? ExcCauseE : MemReadE ? 4'd4 : 4'd6;
    assign ResultNotALUE = |ResultSrcE; // load, PC+4 (jal/jalr) or imm (lui)

    assign SrcAE_input1 = forward(ForwardAE, RD1E, ALUResultM, ExecResultW, MemResultW);

    mux2 #(.XLEN(XLEN)) SrcAEmux (

        .d0 ( PCE          ),
        .d1 ( SrcAE_input1 ),
        .s  ( SrcAsrcE     ),
        .y  ( SrcAE        )

    );

    assign WriteDataE = forward(ForwardBE, RD2E, ALUResultM, ExecResultW, MemResultW);

    mux2 #(.XLEN(XLEN)) SrcBEmux (

        .d0 ( WriteDataE ),
        .d1 ( ImmExtE    ),
        .s  ( ALUSrcE    ),
        .y  ( SrcBE      )

    );

    branch_unit #(.XLEN(XLEN)) bu (

        .SrcAE        ( SrcAE        ),
        .SrcBE        ( SrcBE        ),
        .funct3E      ( funct3E      ),
        .branchTakenE ( branchTakenE )

    );

    // Branch/jump target: PC + imm, or rs1 + imm for jalr - with bit 0
    // cleared, as the ISA has jalr do (riscv-formal found it missing).
    logic [XLEN-1:0] adder_base, target_sum;
    assign adder_base = jumpRegE ? SrcAE_input1 : PCE;

    adder #(.XLEN(XLEN)) add (

        .a ( adder_base ),
        .b ( ImmExtE    ),
        .y ( target_sum )

    );

    assign PCTargetE = {target_sum[XLEN-1:1], target_sum[0] & ~jumpRegE};

    alu #(.XLEN(XLEN)) alu (

        .d0   ( SrcAE       ),
        .d1   ( SrcBE       ),
        .s    ( ALUControlE ),
        .word ( WordE       ),
        .y    ( ALUResultE  )

    );

    // M extension: both units take the forwarded operands; results come in MEM
    logic [XLEN-1:0] MulResultM, DivResult;
    logic            DivBusyE, MulBusyE;

    assign BusyE = DivBusyE | MulBusyE;

    multiplier #(.XLEN(XLEN)) mul (

        .clk    ( clk                               ),
        .hold   ( DMemStall                         ),
        .start  ( MulE & ValidE & ~RedirectM & ~clr ),
        .a      ( SrcAE_input1                      ),
        .b      ( WriteDataE                        ),
        .op     ( funct3E[1:0]                      ),
        .word   ( WordE                             ),
        .busy   ( MulBusyE                          ),
        .result ( MulResultM                        )

    );

    divider #(.XLEN(XLEN)) div (

        .clk    ( clk                      ),
        .rst    ( clr                      ),
        .hold   ( DMemStall                ),
        .start  ( DivE & ~RedirectM & ~clr ),
        .a      ( SrcAE_input1             ),
        .b      ( WriteDataE               ),
        .op     ( funct3E[1:0]             ),
        .word   ( WordE                    ),
        .busy   ( DivBusyE                 ),
        .result ( DivResult                )

    );

    // The access in EX; no write during a redirect (as EXMEMregister) or reset
    assign DMemAddrE   = SrcAE_input1 + ImmExtE;
    assign DMemWriteE  = MemWriteE & ~misalignedE & ~RedirectM & ~clr;
    assign DMemReadE   = MemReadE & ~misalignedE & ~RedirectM & ~clr;
    assign DMemFenceIE = FenceIE & ~RedirectM & ~clr;
    assign DMemWDataE  = WriteDataE;
    assign DMemBEE     = store_byte_enable(funct3E, addr_lo);

    // ----------------------------------------------------------------
    // Memory (MEM) stage
    logic [XLEN-1:0] PCPlus4M;
    logic [2:0]      funct3M;

    logic            MulM, DivM;
    logic [XLEN-1:0] CsrResultM;
    logic            ValidM, CsrM, MretM, FenceIM, ExcM, TakenM, TargetMisM;
    logic [3:0]      ExcCauseM;

    logic [BOFF-1:0] byteAddrM;
    assign byteAddrM = ALUResultM[BOFF-1:0];

    logic [XLEN-1:0] load_data;
    logic [XLEN-1:0] ImmExtM;

    EXMEMregister #(.XLEN(XLEN), .RW(RW)) exmemreg (

        .clk        ( clk     ),
        .clr        ( clr     ),
        .en         ( ~StallM ),
        .bubble     ( FlushM  ),

        // EX stage control signals
        .RegWriteE  ( RegWriteE    ),
        .ResultSrcE ( ResultSrcE   ),
        .MemWriteE  ( MemWriteE    ),
        .funct3E    ( funct3E      ),
        .PCSrcE     ( PCSrcE       ),
        .MulE       ( MulE         ),
        .DivE       ( DivE         ),
        .ValidE     ( ValidE       ),
        .CsrE       ( CsrE         ),
        .MretE      ( MretE        ),
        .FenceIE    ( FenceIE      ),
        .ExcE       ( ExcOutE      ),
        .ExcCauseE  ( ExcCauseOutE ),
        .TakenE     ( TakenE       ),
        .TargetMisE ( targetMisE   ),
        .redirect   ( RedirectM    ),

        // MEM stage control signals
        .RegWriteM  ( RegWriteM  ),
        .ResultSrcM ( ResultSrcM ),
        .MemWriteM  ( MemWriteM  ),
        .funct3M    ( funct3M    ),
        .PCSrcM     ( PCSrcM     ),
        .MulM       ( MulM       ),
        .DivM       ( DivM       ),
        .ValidM     ( ValidM     ),
        .CsrM       ( CsrM       ),
        .MretM      ( MretM      ),
        .FenceIM    ( FenceIM    ),
        .ExcM       ( ExcM       ),
        .ExcCauseM  ( ExcCauseM  ),
        .TakenM     ( TakenM     ),
        .TargetMisM ( TargetMisM ),

        // Datapath inputs & outputs
        .ALUResultE ( ALUResultE ),
        .WriteDataE ( CsrE ? (funct3E[2] ? XLEN'(ImmExtE[16:12]) : SrcAE_input1) : WriteDataE ),
        .RdE        ( RdE        ),
        .ImmExtE    ( ImmExtE    ),
        .PCPlus4E   ( PCPlus4E   ),
        .PCTargetE  ( RedirectE  ),
        .rasPtrE    ( rasPtrE    ),

        .ALUResultM ( ALUResultM ),
        .WriteDataM ( WriteDataM ),
        .RdM        ( RdM        ),
        .ImmExtM    ( ImmExtM    ),
        .PCPlus4M   ( PCPlus4M   ),
        .PCTargetM  ( PCTargetM  ),
        .rasPtrM    ( rasPtrM    )

    );

    assign byteEnable = store_byte_enable(funct3M, byteAddrM);

    loadext #(.XLEN(XLEN)) loadext (

        .LoadTypeM ( funct3M   ),
        .RD_data   ( RD_data   ),
        .byteAddrM ( byteAddrM ),
        .load_data ( load_data )

    );

    // MEM's own result (ResultSrc 01): load data, multiply, divide, CSR read
    logic [XLEN-1:0] MemResultM;
    assign MemResultM = CsrM ? CsrResultM : MulM ? MulResultM : DivM ? DivResult : load_data;

    // Every other result (ALU, PC+4, lui), merged here: WB picks from two
    logic [XLEN-1:0] ExecResultM;
    assign ExecResultM = ResultSrcM[1] ? (ResultSrcM[0] ? ImmExtM : PCPlus4M) : ALUResultM;

    // The CSRs and traps (csr.sv), for the instruction in MEM. A misaligned
    // or refused access's mtval is its address, a misaligned jump's its
    // target, a refused fetch's its PC (csr.sv). A refused access (DMemFault)
    // is a load or store access fault.
    logic            trapM, intrM, csrRedirectM, targetExcM, excM_all;
    logic [3:0]      excCauseM;
    logic [XLEN-1:0] csrTargetM, excTvalM, RedirectTargetM;

    assign targetExcM = TargetMisM & TakenM; // a taken jump to a misaligned target
    assign excM_all   = ExcM | targetExcM | DMemFault;
    assign excCauseM  = targetExcM ? 4'd0 : DMemFault ? (MemWriteM ? 4'd7 : 4'd5) : ExcCauseM;
    assign excTvalM   = targetExcM                                            ? PCTargetM
                      : (DMemFault || ExcCauseM == 4'd4 || ExcCauseM == 4'd6) ? ALUResultM
                      :                                                         '0;

`ifdef RISCV_FORMAL
    // The CSRs before and after the instruction in MEM, for RVFI
    logic [XLEN-1:0] csr_mstatus_r, csr_mstatus_w;
    logic [XLEN-1:0] csr_mie_r, csr_mie_w;
    logic [XLEN-1:0] csr_mtvec_r, csr_mtvec_w;
    logic [XLEN-1:0] csr_mscratch_r, csr_mscratch_w;
    logic [XLEN-1:0] csr_mepc_r, csr_mepc_w;
    logic [XLEN-1:0] csr_mcause_r, csr_mcause_w;
    logic [XLEN-1:0] csr_mtval_r, csr_mtval_w;
    logic [XLEN-1:0] csr_mip_r, csr_mip_w;
    logic [63:0]     csr_mcycle_r, csr_mcycle_w;
    logic [63:0]     csr_minstret_r, csr_minstret_w;
`endif

    csr #(.XLEN(XLEN)) csr_unit (

        .clk          ( clk                           ),
        .rst          ( clr                           ),
        .stall        ( DMemStall                     ),
        .valid        ( ValidM                        ),
        .csr          ( CsrM                          ),
        .addr         ( ImmExtM[11:0]                 ),
        .op           ( funct3M[1:0]                  ),
        .src_zero     ( ImmExtM[16:12] == 5'd0        ),
        .operand      ( WriteDataM                    ),
        .exc          ( excM_all                      ),
        .exc_cause    ( excCauseM                     ),
        .exc_tval     ( excTvalM                      ),
        .mret         ( MretM                         ),
        .fencei       ( FenceIM                       ),
        .pc           ( PCPlus4M - XLEN'(4)           ),
        .next_pc      ( TakenM ? PCTargetM : PCPlus4M ),
        .irq_software ( irq_software                  ),
        .irq_timer    ( irq_timer                     ),
        .irq_external ( irq_external                  ),
        .mtime        ( mtime                         ),
        .rdata        ( CsrResultM                    ),
        .redirect     ( csrRedirectM                  ),
        .target       ( csrTargetM                    ),
        .trap         ( trapM                         ),
        .intr         ( intrM                         )
`ifdef RISCV_FORMAL
        ,
        .rvfi_mstatus_r ( csr_mstatus_r ), .rvfi_mstatus_w ( csr_mstatus_w ),
        .rvfi_mie_r ( csr_mie_r ), .rvfi_mie_w ( csr_mie_w ),
        .rvfi_mtvec_r ( csr_mtvec_r ), .rvfi_mtvec_w ( csr_mtvec_w ),
        .rvfi_mscratch_r ( csr_mscratch_r ), .rvfi_mscratch_w ( csr_mscratch_w ),
        .rvfi_mepc_r ( csr_mepc_r ), .rvfi_mepc_w ( csr_mepc_w ),
        .rvfi_mcause_r ( csr_mcause_r ), .rvfi_mcause_w ( csr_mcause_w ),
        .rvfi_mtval_r ( csr_mtval_r ), .rvfi_mtval_w ( csr_mtval_w ),
        .rvfi_mip_r ( csr_mip_r ), .rvfi_mip_w ( csr_mip_w ),
        .rvfi_mcycle_r ( csr_mcycle_r ), .rvfi_mcycle_w ( csr_mcycle_w ),
        .rvfi_minstret_r ( csr_minstret_r ), .rvfi_minstret_w ( csr_minstret_w )
`endif

    );

    // A trap or mret beats a mispredict (a misaligned taken branch traps)
    assign RedirectM       = PCSrcM | csrRedirectM;
    assign RedirectTargetM = csrRedirectM ? csrTargetM : PCTargetM;

    // ----------------------------------------------------------------
    // Register file writeback (WB) stage
    logic [1:0] ResultSrcW;

    MEMWBregister #(.XLEN(XLEN)) wbreg (

        .clk         ( clk     ),
        .clr         ( clr     ),
        .en          ( ~StallW ),
        .bubble      ( trapM   ),

        // MEM stage control signals
        .RegWriteM   ( RegWriteM  ),
        .ResultSrcM  ( ResultSrcM ),

        // WB stage control signals
        .RegWriteW   ( RegWriteW  ),
        .ResultSrcW  ( ResultSrcW ),

        // Datapath inputs & outputs
        .ExecResultM ( ExecResultM ),
        .MemResultM  ( MemResultM  ),
        .RdM         ( RdM         ),
        .PCPlus4M    ( PCPlus4M    ),

        .ExecResultW ( ExecResultW ),
        .MemResultW  ( MemResultW  ),
        .RdW         ( RdW         ),
        .PCPlus4W    ( PCPlus4W    )

    );

    // The result written back: MEM's own (ResultSrc 01) or ExecResult.
    // EX's forwarding takes the two separately (see forward()).
    assign ResultW = (ResultSrcW == 2'b01) ? MemResultW : ExecResultW;

`ifdef RISCV_FORMAL
    // ----------------------------------------------------------------
    // RVFI: a record per instruction, built down the pipeline and reported as
    // it leaves WB - what the core actually did, which riscv-formal checks.
    // Squashed instructions never retire.

    // Which bytes a load reads, as store_byte_enable does for stores.
    function automatic logic [XLEN/8-1:0] load_byte_mask(input logic [2:0]      funct3,
                                                         input logic [BOFF-1:0] byte_addr);
        // as a store of the same width: lbu, lhu, lwu as lb, lh, lw
        load_byte_mask = funct3[1:0] == 2'b11 ? {(XLEN/8){1'b1}} :
                         store_byte_enable({1'b0, funct3[1:0]}, byte_addr);
    endfunction

    logic              rvfi_valid_E, rvfi_valid_M, rvfi_valid_W, rvfi_intr_next;
    logic [31:0]       rvfi_insn_E, rvfi_insn_M;
    logic [XLEN-1:0]   rvfi_pc_M, rvfi_pc_wdata_M;
    logic [XLEN-1:0]   rvfi_rs1_rdata_M, rvfi_rs2_rdata_M;
    logic [XLEN-1:0]   rvfi_mem_addr_M, rvfi_mem_wdata_M;
    logic [XLEN/8-1:0] rvfi_mem_rmask_M, rvfi_mem_wmask_M;

    // EX: the next PC as the core resolves it, and the memory access.
    logic            is_load_E;
    logic [XLEN-1:0] rvfi_pc_wdata_E, rvfi_mem_wdata_E;

    assign is_load_E       = MemReadE;
    assign rvfi_pc_wdata_E = (JumpE | (BranchE & branchTakenE)) ? PCTargetE : PCPlus4E;

    always_comb begin

        case (funct3E[1:0]) // the store data in every lane it can land in, as memory writes it
            2'b00:   rvfi_mem_wdata_E = {(XLEN/8){WriteDataE[7:0]}};
            2'b01:   rvfi_mem_wdata_E = {(XLEN/16){WriteDataE[15:0]}};
            2'b10:   rvfi_mem_wdata_E = {(XLEN/32){WriteDataE[31:0]}};
            default: rvfi_mem_wdata_E = WriteDataE;
        endcase

    end

    // A divide's operands, held from its first cycle in EX (when it takes them)
    logic            stallE_q;
    logic [XLEN-1:0] rs1_held, rs2_held, rvfi_rs1_E, rvfi_rs2_E;

    assign rvfi_rs1_E = stallE_q ? rs1_held : SrcAE_input1;
    assign rvfi_rs2_E = stallE_q ? rs2_held : WriteDataE;

    always_ff @(posedge clk) begin

        stallE_q <= StallE;
        rs1_held <= rvfi_rs1_E;
        rs2_held <= rvfi_rs2_E;

        // ID -> EX (held, like ID/EX, while a divide runs)
        if (clr) rvfi_valid_E <= 1'b0;
        else if (!StallE) begin
            rvfi_valid_E <= validD & ~FlushE;
            rvfi_insn_E  <= InstrD;
        end

        // EX -> MEM (nothing moves on while a divide holds in EX, or while
        // the data memory stalls)
        if (clr) rvfi_valid_M <= 1'b0;
        else if (!StallM) begin
            rvfi_valid_M     <= rvfi_valid_E & ~RedirectM & ~FlushM;
            rvfi_insn_M      <= rvfi_insn_E;
            rvfi_pc_M        <= PCE;
            rvfi_pc_wdata_M  <= rvfi_pc_wdata_E;
            rvfi_rs1_rdata_M <= rvfi_rs1_E;
            rvfi_rs2_rdata_M <= rvfi_rs2_E;
            rvfi_mem_addr_M  <= (is_load_E | MemWriteE) ? {DMemAddrE[XLEN-1:BOFF], {BOFF{1'b0}}} : '0;
            rvfi_mem_rmask_M <= is_load_E ? load_byte_mask(funct3E, DMemAddrE[BOFF-1:0]) : '0;
            rvfi_mem_wmask_M <= MemWriteE ? DMemBEE : '0;
            rvfi_mem_wdata_M <= MemWriteE ? rvfi_mem_wdata_E : '0;
        end

        // MEM -> WB
        if (clr) rvfi_valid_W <= 1'b0;
        else if (!StallW) begin
            rvfi_valid_W            <= rvfi_valid_M;
            rvfi_trap               <= trapM;
            rvfi_intr_next          <= intrM;
            rvfi_csr_mip_rdata      <= csr_mip_r;
            rvfi_csr_mip_wdata      <= csr_mip_w;
            rvfi_csr_mstatus_rdata  <= csr_mstatus_r;
            rvfi_csr_mstatus_wdata  <= csr_mstatus_w;
            rvfi_csr_mie_rdata      <= csr_mie_r;
            rvfi_csr_mie_wdata      <= csr_mie_w;
            rvfi_csr_mtvec_rdata    <= csr_mtvec_r;
            rvfi_csr_mtvec_wdata    <= csr_mtvec_w;
            rvfi_csr_mscratch_rdata <= csr_mscratch_r;
            rvfi_csr_mscratch_wdata <= csr_mscratch_w;
            rvfi_csr_mepc_rdata     <= csr_mepc_r;
            rvfi_csr_mepc_wdata     <= csr_mepc_w;
            rvfi_csr_mcause_rdata   <= csr_mcause_r;
            rvfi_csr_mcause_wdata   <= csr_mcause_w;
            rvfi_csr_mtval_rdata    <= csr_mtval_r;
            rvfi_csr_mtval_wdata    <= csr_mtval_w;
            rvfi_csr_mcycle_rdata   <= csr_mcycle_r;
            rvfi_csr_mcycle_wdata   <= csr_mcycle_w;
            rvfi_csr_minstret_rdata <= csr_minstret_r;
            rvfi_csr_minstret_wdata <= csr_minstret_w;
            rvfi_insn               <= rvfi_insn_M;
            rvfi_pc_rdata           <= rvfi_pc_M;
            rvfi_pc_wdata           <= (trapM || (MretM && csrRedirectM)) ? csrTargetM : rvfi_pc_wdata_M;
            rvfi_rs1_rdata          <= rvfi_rs1_rdata_M;
            rvfi_rs2_rdata          <= rvfi_rs2_rdata_M;
            rvfi_mem_addr           <= rvfi_mem_addr_M;
            rvfi_mem_rmask          <= trapM ? '0 : rvfi_mem_rmask_M;
            rvfi_mem_wmask          <= trapM ? '0 : rvfi_mem_wmask_M;
            rvfi_mem_wdata          <= rvfi_mem_wdata_M;
            rvfi_mem_rdata          <= (rvfi_mem_rmask_M != '0) ? RD_data : '0;
        end

        // Retirement order
        if (clr)             rvfi_order <= 64'd0;
        else if (rvfi_valid) rvfi_order <= rvfi_order + 64'd1;
        // rvfi_intr: the first instruction retiring after a trap or interrupt
        if (clr)             rvfi_intr <= 1'b0;
        else if (rvfi_valid) rvfi_intr <= rvfi_trap | rvfi_intr_next;

    end

    // An instruction can sit in WB for several cycles while the data memory
    // stalls; it retires - is reported - in the cycle it leaves.
    assign rvfi_valid = rvfi_valid_W & ~StallW;

    // CSRs: each instruction's before and after (csr.sv), whole
    assign rvfi_csr_mstatus_rmask  = '1;
    assign rvfi_csr_mstatus_wmask  = '1;
    assign rvfi_csr_mie_rmask      = '1;
    assign rvfi_csr_mie_wmask      = '1;
    assign rvfi_csr_mtvec_rmask    = '1;
    assign rvfi_csr_mtvec_wmask    = '1;
    assign rvfi_csr_mscratch_rmask = '1;
    assign rvfi_csr_mscratch_wmask = '1;
    assign rvfi_csr_mepc_rmask     = '1;
    assign rvfi_csr_mepc_wmask     = '1;
    assign rvfi_csr_mcause_rmask   = '1;
    assign rvfi_csr_mcause_wmask   = '1;
    assign rvfi_csr_mtval_rmask    = '1;
    assign rvfi_csr_mtval_wmask    = '1;
    assign rvfi_csr_mip_rmask      = '1;
    assign rvfi_csr_mip_wmask      = '1;
    assign rvfi_csr_mcycle_rmask   = '1;
    assign rvfi_csr_mcycle_wmask   = '1;
    assign rvfi_csr_minstret_rmask = '1;
    assign rvfi_csr_minstret_wmask = '1;

    // WB: the register write. Registers x0 reads as zero in, and is never
    // written - RVFI reports both as register 0, value 0.
    assign rvfi_rs1_addr = rvfi_insn[19:15];
    assign rvfi_rs2_addr = rvfi_insn[24:20];
    assign rvfi_rd_addr  = (RegWriteW && RdW != 5'd0) ? RdW : 5'd0;
    assign rvfi_rd_wdata = (RegWriteW && RdW != 5'd0) ? ResultW : '0;
`endif

endmodule // datapath
