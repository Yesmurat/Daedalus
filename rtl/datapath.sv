module datapath #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        clr,

    // Control signals
    input  logic        RegWriteD,
    input  logic [1:0]  ResultSrcD,
    input  logic        MemWriteD,
    input  logic        MemReadD,
    input  logic        JumpD,
    input  logic        BranchD,
    input  logic [3:0]  ALUControlD,
    input  logic        ALUSrcD,
    input  logic [2:0]  ImmSrcD,
    input  logic        SrcAsrcD,
    input  logic [2:0]  funct3D,
    input  logic        jumpRegD,
    input  logic        MulD,
    input  logic        DivD,
    input  logic        CsrD,
    input  logic        EcallD,
    input  logic        EbreakD,
    input  logic        MretD,
    input  logic        IllegalD,

    // Inputs from the hazard unit
    input  logic        StallF,
    input  logic        StallD,
    input  logic        StallE,
    input  logic        StallM,
    input  logic        StallW,
    input  logic        DMemStall,  // the data access in MEM isn't done (freezes the units too)
    input  logic        FlushD,
    input  logic        FlushE,
    input  logic        FlushM,
    input  logic [1:0]  ForwardAD,
    input  logic [1:0]  ForwardBD,

    input  logic [31:0] RD_instr,
    input  logic [31:0] RD_data,

    // Interrupt lines (mip) and the SoC's timer (the time CSR)
    input  logic        irq_software,
    input  logic        irq_timer,
    input  logic        irq_external,
    input  logic [63:0] mtime,

    // Memory ports, addressed a cycle ahead so both memories can be
    // synchronous-read RAM (SRAM, or a cache's arrays): the instruction
    // memory gets the PC IF will hold next cycle, and the data memory is read
    // and written from EX, so load data is ready in MEM. A store writes from
    // EX safely: the only thing that can still cancel it there is a redirect
    // from MEM (RedirectM), decided from flops: a mispredict, a trap or mret.
    output logic [31:0] IMemAddr,
    output logic [31:0] DMemAddrE,
    output logic        DMemWriteE,
    output logic        DMemReadE,
    output logic [31:0] DMemWDataE, // store data in its low bits (see dmem)
    output logic [3:0]  DMemBEE,

    output logic [31:0] PCF,
    output logic [31:0] InstrD,  // input to the control unit

    // The same stores, a cycle later, as they retire through MEM - for
    // external observation (the testbench watches these), not memory
    output logic [31:0] ALUResultM,
    output logic [31:0] WriteDataM,
    output logic        MemWriteM,
    output logic [3:0]  byteEnable,

    // Outputs to the hazard unit
    output logic [4:0]  Rs1D,
    output logic [4:0]  Rs2D,
    output logic [4:0]  RdE,
    output logic        RegWriteE,
    output logic        RedirectM,  // fetch is redirected from MEM (see csr.sv)
    output logic        ResultNotALUE,
    output logic        DivBusyE,
    output logic        RegWriteM,
    output logic        RegWriteW,
    output logic [4:0]  RdM,
    output logic [4:0]  RdW,

    // Outputs for external retirement/commit tracing (e.g. a golden-model
    // comparison harness) - not used by the core itself
    output logic [31:0] ResultW, // value written back to RdW
    output logic [31:0] PCPlus4W // PC of the retiring instr + 4

`ifdef RISCV_FORMAL
    ,
    // RISC-V Formal Interface (riscv-formal's RVFI), formal builds only:
    // each instruction as it retires from WB - see the end of this module.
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
    output logic [31:0] rvfi_mem_wdata,
    output logic        rvfi_trap,
    output logic        rvfi_intr,
    output logic [31:0] rvfi_csr_mstatus_rmask, rvfi_csr_mstatus_wmask, rvfi_csr_mstatus_rdata, rvfi_csr_mstatus_wdata,
    output logic [31:0] rvfi_csr_mie_rmask, rvfi_csr_mie_wmask, rvfi_csr_mie_rdata, rvfi_csr_mie_wdata,
    output logic [31:0] rvfi_csr_mtvec_rmask, rvfi_csr_mtvec_wmask, rvfi_csr_mtvec_rdata, rvfi_csr_mtvec_wdata,
    output logic [31:0] rvfi_csr_mscratch_rmask, rvfi_csr_mscratch_wmask, rvfi_csr_mscratch_rdata, rvfi_csr_mscratch_wdata,
    output logic [31:0] rvfi_csr_mepc_rmask, rvfi_csr_mepc_wmask, rvfi_csr_mepc_rdata, rvfi_csr_mepc_wdata,
    output logic [31:0] rvfi_csr_mcause_rmask, rvfi_csr_mcause_wmask, rvfi_csr_mcause_rdata, rvfi_csr_mcause_wdata,
    output logic [31:0] rvfi_csr_mtval_rmask, rvfi_csr_mtval_wmask, rvfi_csr_mtval_rdata, rvfi_csr_mtval_wdata,
    output logic [31:0] rvfi_csr_mip_rmask, rvfi_csr_mip_wmask, rvfi_csr_mip_rdata, rvfi_csr_mip_wdata,
    output logic [63:0] rvfi_csr_mcycle_rmask, rvfi_csr_mcycle_wmask, rvfi_csr_mcycle_rdata, rvfi_csr_mcycle_wdata,
    output logic [63:0] rvfi_csr_minstret_rmask, rvfi_csr_minstret_wmask, rvfi_csr_minstret_rdata, rvfi_csr_minstret_wdata
`endif

);

    // Which byte lanes a store writes: funct3 gives the width (sb/sh/sw),
    // the address's low bits the lane. Zero for anything that isn't a store
    // width (the write enable is what actually gates the write).
    function automatic logic [3:0] store_byte_enable(input logic [2:0] funct3,
                                                     input logic [1:0] byte_addr);
        case (funct3)
            3'b000:  store_byte_enable = 4'b0001 << byte_addr;             // sb
            3'b001:  store_byte_enable = byte_addr[1] ? 4'b1100 : 4'b0011; // sh
            3'b010:  store_byte_enable = 4'b1111;                          // sw
            default: store_byte_enable = 4'b0000;
        endcase
    endfunction

    // Forwarding. The hazard unit picks each operand's source a cycle early,
    // from the instruction in ID (see hazard.sv): 10 = MEM, 01 = WB. For WB
    // that's the instruction in MEM now, and its ResultSrcM says which of
    // WB's two results it will have: MEM's own (ResultSrc 01: load data, a
    // multiply, divide or CSR read) or the rest, merged in MEM (ExecResult).
    // The choice goes into ID/EX one-hot - register file, MEM's ALU result,
    // WB's ExecResult, WB's MemResult - so EX picks an operand with one
    // AND-OR level straight from registers, with WB's result mux off EX's
    // critical path.
    function automatic logic [3:0] fwd_onehot(input logic [1:0] sel,
                                              input logic [1:0] result_src_m);
        logic from_wb_mem;
        from_wb_mem = (result_src_m == 2'b01);
        fwd_onehot  = {sel == 2'b01 &&  from_wb_mem,
                       sel == 2'b01 && !from_wb_mem,
                       sel == 2'b10,
                       sel == 2'b00};
    endfunction

    function automatic logic [31:0] forward(input logic [3:0]  sel,
                                            input logic [31:0] rf, mem, wb_exec, wb_mem);
        forward = ({32{sel[0]}} & rf)      | ({32{sel[1]}} & mem) |
                  ({32{sel[2]}} & wb_exec) | ({32{sel[3]}} & wb_mem);
    endfunction

    // The forwarding sources and the selects' input, from later stages
    logic [1:0]  ResultSrcM;
    logic [31:0] ExecResultW, MemResultW;

    // PC mux. Fetch goes on to PC+4, or to the target of a branch or jump
    // predicted taken in IF (see branch_predict.sv) - unless a mispredicted
    // branch, a jalr, a trap or mret in MEM redirects it (RedirectM), which takes priority:
    // everything behind that instruction is on the wrong path.
    logic [31:0] PCPlus4F, PCTargetE, PCTargetM, PCF_new;
    logic        predTakenF;
    logic [31:0] predTargetF, PCNextF;
    logic [1:0]  predCtrF;

    // Its updates come from EX (signals declared there).
    logic        BranchE, branchTakenE;
    logic [31:0] PCE, ImmExtE;
    logic [1:0]  predCtrE;

    branch_predict bp (

        .clk             ( clk              ),
        .fetch_addr      ( IMemAddr         ),
        .instr           ( RD_instr         ),
        .pc              ( PCF              ),
        .taken           ( predTakenF       ),
        .target          ( predTargetF      ),
        .counter         ( predCtrF         ),
        .update          ( BranchE & ~RedirectM ),
        .update_pc       ( PCE              ),
        .update_backward ( ImmExtE[31]      ),
        .update_taken    ( branchTakenE     ),
        .update_counter  ( predCtrE         )

    );

    mux2 prednextmux (

        .d0 ( PCPlus4F    ),
        .d1 ( predTargetF ),
        .s  ( predTakenF  ),
        .y  ( PCNextF     )

    );

    mux2 pcmux (

        .d0 ( PCNextF   ),
        .d1 ( RedirectTargetM ),
        .s  ( RedirectM       ),
        .y  ( PCF_new   )

    );

    // Instruction memory address: what the PC register below will hold
    // after this edge, so a synchronous-read memory has the instruction at
    // PCF ready on RD_instr throughout the cycle PCF holds it.
    assign IMemAddr = clr ? RESET_VECTOR : (StallF ? PCF : PCF_new);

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
    logic        predTakenD;
    logic [1:0]  predCtrD;

    assign Rs1D = InstrD[19:15];
    assign Rs2D = InstrD[24:20];
    assign RdD  = InstrD[11:7];

    IFIDregister ifidreg (

        .clk      ( clk          ),
        .clr      ( FlushD | clr ),
        .en       ( ~StallD      ),
        .RD_instr ( RD_instr     ),
        .PCF      ( PCF          ),
        .PCPlus4F   ( PCPlus4F     ),
        .predTakenF ( predTakenF   ),
        .predCtrF   ( predCtrF     ),
        .InstrD     ( InstrD       ),
        .PCD        ( PCD          ),
        .PCPlus4D   ( PCPlus4D     ),
        .predTakenD ( predTakenD   ),
        .predCtrD   ( predCtrD     ),
        .validD     ( validD       )

    );

    // The register file reads synchronously (as a RAM), so it's addressed a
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
    logic [31:0] RD1E, RD2E;
    logic [31:0] PCPlus4E;

    logic [31:0] SrcAE, SrcBE;
    logic [31:0] WriteDataE;
    logic [31:0] SrcAE_input1;
    logic [31:0] ALUResultE;

    logic [3:0] ForwardAE, ForwardBE;
    logic [1:0] ResultSrcE;
    logic       MemWriteE, MemReadE, JumpE;
    logic [3:0] ALUControlE;
    logic       ALUSrcE;
    logic       SrcAsrcE;
    logic [2:0] funct3E;
    logic       jumpRegE;
    logic       predTakenE;
    logic       MulE, DivE;
    logic       ValidE, CsrE, MretE, ExcE;
    logic [3:0] ExcCauseE;

    IDEXregister idexreg (

        .clk         ( clk          ),
        .clr         ( FlushE | clr ),
        .en          ( ~StallE | clr ), // reset beats a hold
        .validD      ( validD       ),

        // ID stage control signals
        .RegWriteD   ( RegWriteD    ),
        .ResultSrcD  ( ResultSrcD   ),
        .MemWriteD   ( MemWriteD    ),
        .MemReadD    ( MemReadD     ),
        .JumpD       ( JumpD        ),
        .BranchD     ( BranchD      ),
        .ALUControlD ( ALUControlD  ),
        .ALUSrcD     ( ALUSrcD      ),
        .SrcAsrcD    ( SrcAsrcD     ),
        .funct3D     ( funct3D      ),
        .jumpRegD    ( jumpRegD     ),
        .MulD        ( MulD         ),
        .DivD        ( DivD         ),
        .CsrD        ( CsrD         ),
        .MretD       ( MretD        ),
        .ExcD        ( IllegalD | EcallD | EbreakD ),
        .ExcCauseD   ( IllegalD ? 4'd2 : EbreakD ? 4'd3 : 4'd11 ),

        // EX stage control signals
        .RegWriteE   ( RegWriteE    ),
        .ResultSrcE  ( ResultSrcE   ),
        .MemWriteE   ( MemWriteE    ),
        .MemReadE    ( MemReadE     ),
        .JumpE       ( JumpE        ),
        .BranchE     ( BranchE      ),
        .ALUControlE ( ALUControlE  ),
        .ALUSrcE     ( ALUSrcE      ),
        .SrcAsrcE    ( SrcAsrcE     ),
        .funct3E     ( funct3E      ),
        .jumpRegE    ( jumpRegE     ),
        .MulE        ( MulE         ),
        .DivE        ( DivE         ),
        .ValidE      ( ValidE       ),
        .CsrE        ( CsrE         ),
        .MretE       ( MretE        ),
        .ExcE        ( ExcE         ),
        .ExcCauseE   ( ExcCauseE    ),

        // Datapath inputs & outputs
        .RD1         ( RD1          ),
        .RD2         ( RD2          ),
        .PCD         ( PCD          ),
        .ForwardAD   ( fwd_onehot(ForwardAD, ResultSrcM) ),
        .ForwardBD   ( fwd_onehot(ForwardBD, ResultSrcM) ),
        .RdD         ( RdD          ),
        .ImmExtD     ( ImmExtD      ),
        .PCPlus4D    ( PCPlus4D     ),
        .predTakenD  ( predTakenD   ),
        .predCtrD    ( predCtrD     ),

        .RD1E        ( RD1E         ),
        .RD2E        ( RD2E         ),
        .PCE         ( PCE          ),
        .ForwardAE   ( ForwardAE    ),
        .ForwardBE   ( ForwardBE    ),
        .RdE         ( RdE          ),
        .ImmExtE     ( ImmExtE      ),
        .PCPlus4E    ( PCPlus4E     ),
        .predTakenE  ( predTakenE   ),
        .predCtrE    ( predCtrE     )

    );

    // Redirect from MEM: a branch whose prediction was wrong - to its target
    // if it's taken after all, to PC+4 if not - or a jalr, which isn't
    // predicted. jal never needs one: IF always predicts it, correctly.
    // (Selecting the redirect target here, after the branch compare, places
    // and routes faster than registering the select and picking it in MEM.)
    logic        PCSrcE, PCSrcM;
    logic [31:0] RedirectE;
    assign PCSrcE    = (BranchE & (branchTakenE ^ predTakenE)) | (JumpE & jumpRegE);
    assign RedirectE = (BranchE & ~branchTakenE) ? PCPlus4E : PCTargetE;

    // Exceptions found in EX: a load or store to a misaligned address, which
    // then doesn't access memory, or a jump or branch to one - which traps
    // only if taken, so that's decided in MEM, from TakenM. ID's (illegal
    // instruction, ecall, ebreak) come first; they never access memory or
    // jump. All are taken in MEM (csr.sv).
    //
    // Only the addresses' two low bits matter, so they're added on their
    // own, off the ALU's and target adder's long paths.
    logic       TakenE, misalignedE, targetMisE, ExcOutE;
    logic [1:0] addr_lo, target_lo;
    logic [3:0] ExcCauseOutE;

    assign TakenE       = JumpE | (BranchE & branchTakenE);
    assign addr_lo      = SrcAE_input1[1:0] + ImmExtE[1:0];
    assign target_lo    = (jumpRegE ? SrcAE_input1[1:0] : PCE[1:0]) + ImmExtE[1:0];
    assign misalignedE  = (MemReadE | MemWriteE) &
                          ((funct3E[1:0] == 2'b01 && addr_lo[0]) ||
                           (funct3E[1:0] == 2'b10 && addr_lo != 2'b00));
    assign targetMisE   = (JumpE | BranchE) & target_lo[1];
    assign ExcOutE      = ExcE | misalignedE;
    assign ExcCauseOutE = ExcE ? ExcCauseE : MemReadE ? 4'd4 : 4'd6;
    assign ResultNotALUE = |ResultSrcE; // load, PC+4 (jal/jalr) or imm (lui)

    assign SrcAE_input1 = forward(ForwardAE, RD1E, ALUResultM, ExecResultW, MemResultW);

    mux2 SrcAEmux (

        .d0 ( PCE          ),
        .d1 ( SrcAE_input1 ),
        .s  ( SrcAsrcE     ),
        .y  ( SrcAE        )

    );

    assign WriteDataE = forward(ForwardBE, RD2E, ALUResultM, ExecResultW, MemResultW);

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

    // Branch/jump target: PC + imm, or rs1 + imm for jalr - with bit 0
    // cleared, as the ISA has jalr do (riscv-formal found it missing).
    logic [31:0] adder_base, target_sum;
    assign adder_base = jumpRegE ? SrcAE_input1 : PCE;

    adder add (

        .a ( adder_base ),
        .b ( ImmExtE    ),
        .y ( target_sum )

    );

    assign PCTargetE = {target_sum[31:1], target_sum[0] & ~jumpRegE};

    alu alu (

        .d0 ( SrcAE       ),
        .d1 ( SrcBE       ),
        .s  ( ALUControlE ),
        .y  ( ALUResultE  )

    );

    // M extension: rs1 and rs2 after forwarding go to the multiplier (two
    // stages, EX and MEM) and the divider (iterative, holding the divide in
    // EX while it runs). Both deliver their result in MEM - see below.
    logic [31:0] MulResultM, DivResult;

    multiplier mul (

        .clk    ( clk           ),
        .hold   ( DMemStall     ),
        .a      ( SrcAE_input1  ),
        .b      ( WriteDataE    ),
        .op     ( funct3E[1:0]  ),
        .result ( MulResultM    )

    );

    divider div (

        .clk    ( clk                     ),
        .rst    ( clr                     ),
        .hold   ( DMemStall               ),
        .start  ( DivE & ~RedirectM & ~clr ),
        .a      ( SrcAE_input1            ),
        .b      ( WriteDataE              ),
        .op     ( funct3E[1:0]            ),
        .busy   ( DivBusyE                ),
        .result ( DivResult               )

    );

    // Data memory access from EX (see the port list). A store in EX is
    // squashed while a redirect is under way, exactly as EXMEMregister
    // squashes it on entry to MEM, and nothing writes during reset.
    assign DMemAddrE  = SrcAE_input1 + ImmExtE;
    assign DMemWriteE = MemWriteE & ~misalignedE & ~RedirectM & ~clr;
    assign DMemReadE  = MemReadE & ~misalignedE & ~RedirectM & ~clr;
    assign DMemWDataE = WriteDataE;
    assign DMemBEE    = store_byte_enable(funct3E, addr_lo);

    // ----------------------------------------------------------------
    // Memory (MEM) stage
    logic [31:0] PCPlus4M;
    logic [2:0]  funct3M;

    logic       MulM, DivM;
    logic [31:0] CsrResultM;
    logic       ValidM, CsrM, MretM, ExcM, TakenM, TargetMisM;
    logic [3:0] ExcCauseM;

    logic [1:0] byteAddrM;
    assign byteAddrM = ALUResultM[1:0];

    logic [31:0] load_data;
    logic [31:0] ImmExtM;

    EXMEMregister exmemreg (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .en         ( ~StallM    ),
        .bubble     ( FlushM     ),

        // EX stage control signals
        .RegWriteE  ( RegWriteE  ),
        .ResultSrcE ( ResultSrcE ),
        .MemWriteE  ( MemWriteE  ),
        .funct3E    ( funct3E    ),
        .PCSrcE     ( PCSrcE     ),
        .MulE       ( MulE       ),
        .DivE       ( DivE       ),
        .ValidE     ( ValidE       ),
        .CsrE       ( CsrE         ),
        .MretE      ( MretE        ),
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
        .ExcM       ( ExcM       ),
        .ExcCauseM  ( ExcCauseM  ),
        .TakenM     ( TakenM     ),
        .TargetMisM ( TargetMisM ),

        // Datapath inputs & outputs
        .ALUResultE ( ALUResultE ),
        .WriteDataE ( CsrE ? (funct3E[2] ? {27'b0, ImmExtE[16:12]} : SrcAE_input1) : WriteDataE ),
        .RdE        ( RdE        ),
        .ImmExtE    ( ImmExtE    ),
        .PCPlus4E   ( PCPlus4E   ),
        .PCTargetE  ( RedirectE  ),

        .ALUResultM ( ALUResultM ),
        .WriteDataM ( WriteDataM ),
        .RdM        ( RdM        ),
        .ImmExtM    ( ImmExtM    ),
        .PCPlus4M   ( PCPlus4M   ),
        .PCTargetM  ( PCTargetM  )

    );

    assign byteEnable = store_byte_enable(funct3M, byteAddrM);

    loadext loadext (

        .LoadTypeM ( funct3M   ),
        .RD_data   ( RD_data   ),
        .byteAddrM ( byteAddrM ),
        .load_data ( load_data )

    );

    // The result MEM produces (ResultSrc 01): load data, or the multiplier's
    // or divider's result. Picked here, before MEM/WB, rather than as another
    // input to WB's result mux, which starts the forwarding path.
    logic [31:0] MemResultM;
    assign MemResultM = CsrM ? CsrResultM : MulM ? MulResultM : DivM ? DivResult : load_data;

    // Every other result (ResultSrc 00, 10, 11): the ALU's, PC+4 (jal, jalr)
    // or the immediate (lui). Merged here too, from MEM's registers, so WB
    // has just two results to choose from - and EX's forwarding takes either
    // straight from MEM/WB (see forward() above).
    logic [31:0] ExecResultM;
    assign ExecResultM = ResultSrcM[1] ? (ResultSrcM[0] ? ImmExtM : PCPlus4M) : ALUResultM;

    // The CSRs and traps (csr.sv), for the instruction in MEM. A misaligned
    // access's mtval is its address, a misaligned jump's its target.
    logic        trapM, intrM, csrRedirectM, targetExcM, excM_all;
    logic [3:0]  excCauseM;
    logic [31:0] csrTargetM, excTvalM, RedirectTargetM;

    assign targetExcM = TargetMisM & TakenM; // a taken jump to a misaligned target
    assign excM_all   = ExcM | targetExcM;
    assign excCauseM  = targetExcM ? 4'd0 : ExcCauseM;
    assign excTvalM   = targetExcM                               ? PCTargetM
                      : (ExcCauseM == 4'd4 || ExcCauseM == 4'd6) ? ALUResultM
                      :                                            32'b0;

`ifdef RISCV_FORMAL
    // The CSRs before and after the instruction in MEM, for RVFI
    logic [31:0] csr_mstatus_r, csr_mstatus_w;
    logic [31:0] csr_mie_r, csr_mie_w;
    logic [31:0] csr_mtvec_r, csr_mtvec_w;
    logic [31:0] csr_mscratch_r, csr_mscratch_w;
    logic [31:0] csr_mepc_r, csr_mepc_w;
    logic [31:0] csr_mcause_r, csr_mcause_w;
    logic [31:0] csr_mtval_r, csr_mtval_w;
    logic [31:0] csr_mip_r, csr_mip_w;
    logic [63:0] csr_mcycle_r, csr_mcycle_w;
    logic [63:0] csr_minstret_r, csr_minstret_w;
`endif

    csr csr_unit (

        .clk          ( clk                          ),
        .rst          ( clr                          ),
        .stall        ( DMemStall                    ),
        .valid        ( ValidM                       ),
        .csr          ( CsrM                         ),
        .addr         ( ImmExtM[11:0]                ),
        .op           ( funct3M[1:0]                 ),
        .src_zero     ( ImmExtM[16:12] == 5'd0       ),
        .operand      ( WriteDataM                   ),
        .exc          ( excM_all                     ),
        .exc_cause    ( excCauseM                    ),
        .exc_tval     ( excTvalM                     ),
        .mret         ( MretM                        ),
        .pc           ( PCPlus4M - 32'd4             ),
        .next_pc      ( TakenM ? PCTargetM : PCPlus4M ),
        .irq_software ( irq_software                 ),
        .irq_timer    ( irq_timer                    ),
        .irq_external ( irq_external                 ),
        .mtime        ( mtime                        ),
        .rdata        ( CsrResultM                   ),
        .redirect     ( csrRedirectM                 ),
        .target       ( csrTargetM                   ),
        .trap         ( trapM                        ),
        .intr         ( intrM                        )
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

    // A trap or mret goes ahead of a mispredict's redirect (the instruction
    // in MEM can be a misaligned taken branch, or one followed by an
    // interrupt).
    assign RedirectM       = PCSrcM | csrRedirectM;
    assign RedirectTargetM = csrRedirectM ? csrTargetM : PCTargetM;

    // ----------------------------------------------------------------
    // Register file writeback (WB) stage
    logic [1:0]  ResultSrcW;

    MEMWBregister wbreg (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .en         ( ~StallW    ),
        .bubble     ( trapM      ),

        // MEM stage control signals
        .RegWriteM  ( RegWriteM  ),
        .ResultSrcM ( ResultSrcM ),

        // WB stage control signals
        .RegWriteW  ( RegWriteW  ),
        .ResultSrcW ( ResultSrcW ),

        // Datapath inputs & outputs
        .ExecResultM ( ExecResultM ),
        .MemResultM  ( MemResultM  ),
        .RdM         ( RdM         ),
        .PCPlus4M    ( PCPlus4M    ),

        .ExecResultW ( ExecResultW ),
        .MemResultW  ( MemResultW   ),
        .RdW         ( RdW         ),
        .PCPlus4W    ( PCPlus4W    )

    );

    // The result written back: MEM's own (ResultSrc 01) or ExecResult.
    // EX's forwarding takes the two separately (see forward()).
    assign ResultW = (ResultSrcW == 2'b01) ? MemResultW : ExecResultW;

`ifdef RISCV_FORMAL
    // ----------------------------------------------------------------
    // RVFI: a record per instruction, built up as it goes down the pipeline
    // and reported as it leaves WB. It reports what the core actually did -
    // the operand values after forwarding, the next PC as the core worked
    // it out - and riscv-formal checks that against the ISA spec, and each
    // instruction against the next (see formal/). The record's valid bit
    // follows the pipeline's own squashes: an instruction flushed in ID
    // (validD), turned into a bubble entering EX (FlushE: a load-use stall
    // or a redirect), or squashed in EX by a redirect from MEM never
    // retires.

    // Which bytes a load reads, as store_byte_enable does for stores.
    function automatic logic [3:0] load_byte_mask(input logic [2:0] funct3,
                                                  input logic [1:0] byte_addr);
        case (funct3[1:0])
            2'b00:   load_byte_mask = 4'b0001 << byte_addr;             // lb, lbu
            2'b01:   load_byte_mask = byte_addr[1] ? 4'b1100 : 4'b0011; // lh, lhu
            default: load_byte_mask = 4'b1111;                          // lw
        endcase
    endfunction

    logic        rvfi_valid_E, rvfi_valid_M, rvfi_valid_W, rvfi_intr_next;
    logic [31:0] rvfi_insn_E, rvfi_insn_M;
    logic [31:0] rvfi_pc_M, rvfi_pc_wdata_M;
    logic [31:0] rvfi_rs1_rdata_M, rvfi_rs2_rdata_M;
    logic [31:0] rvfi_mem_addr_M, rvfi_mem_wdata_M;
    logic [3:0]  rvfi_mem_rmask_M, rvfi_mem_wmask_M;

    // EX: the next PC as the core resolves it, and the memory access.
    logic        is_load_E;
    logic [31:0] rvfi_pc_wdata_E, rvfi_mem_wdata_E;

    assign is_load_E       = MemReadE;
    assign rvfi_pc_wdata_E = (JumpE | (BranchE & branchTakenE)) ? PCTargetE : PCPlus4E;

    always_comb begin
        case (funct3E[1:0]) // the store data in every lane it can land in, as dmem.sv writes it
            2'b00:   rvfi_mem_wdata_E = {4{WriteDataE[7:0]}};
            2'b01:   rvfi_mem_wdata_E = {2{WriteDataE[15:0]}};
            default: rvfi_mem_wdata_E = WriteDataE;
        endcase
    end

    // A divide's operands are read the cycle it comes into EX (the divider
    // takes them then); by the time it leaves, the forwarding paths it took
    // them from have moved on. So hold them from that first cycle.
    logic        stallE_q;
    logic [31:0] rs1_held, rs2_held, rvfi_rs1_E, rvfi_rs2_E;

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
            rvfi_mem_addr_M  <= (is_load_E | MemWriteE) ? {DMemAddrE[31:2], 2'b00} : 32'b0;
            rvfi_mem_rmask_M <= is_load_E ? load_byte_mask(funct3E, DMemAddrE[1:0]) : 4'b0;
            rvfi_mem_wmask_M <= MemWriteE ? DMemBEE : 4'b0;
            rvfi_mem_wdata_M <= MemWriteE ? rvfi_mem_wdata_E : 32'b0;
        end

        // MEM -> WB
        if (clr) rvfi_valid_W <= 1'b0;
        else if (!StallW) begin
            rvfi_valid_W   <= rvfi_valid_M;
            rvfi_trap      <= trapM;
            rvfi_intr_next <= intrM;
            rvfi_csr_mip_rdata <= csr_mip_r;
            rvfi_csr_mip_wdata <= csr_mip_w;
            rvfi_csr_mstatus_rdata <= csr_mstatus_r;
            rvfi_csr_mstatus_wdata <= csr_mstatus_w;
            rvfi_csr_mie_rdata <= csr_mie_r;
            rvfi_csr_mie_wdata <= csr_mie_w;
            rvfi_csr_mtvec_rdata <= csr_mtvec_r;
            rvfi_csr_mtvec_wdata <= csr_mtvec_w;
            rvfi_csr_mscratch_rdata <= csr_mscratch_r;
            rvfi_csr_mscratch_wdata <= csr_mscratch_w;
            rvfi_csr_mepc_rdata <= csr_mepc_r;
            rvfi_csr_mepc_wdata <= csr_mepc_w;
            rvfi_csr_mcause_rdata <= csr_mcause_r;
            rvfi_csr_mcause_wdata <= csr_mcause_w;
            rvfi_csr_mtval_rdata <= csr_mtval_r;
            rvfi_csr_mtval_wdata <= csr_mtval_w;
            rvfi_csr_mcycle_rdata <= csr_mcycle_r;
            rvfi_csr_mcycle_wdata <= csr_mcycle_w;
            rvfi_csr_minstret_rdata <= csr_minstret_r;
            rvfi_csr_minstret_wdata <= csr_minstret_w;
            rvfi_insn      <= rvfi_insn_M;
            rvfi_pc_rdata  <= rvfi_pc_M;
            rvfi_pc_wdata  <= (trapM || (MretM && csrRedirectM)) ? csrTargetM : rvfi_pc_wdata_M;
            rvfi_rs1_rdata <= rvfi_rs1_rdata_M;
            rvfi_rs2_rdata <= rvfi_rs2_rdata_M;
            rvfi_mem_addr  <= rvfi_mem_addr_M;
            rvfi_mem_rmask <= trapM ? 4'b0 : rvfi_mem_rmask_M;
            rvfi_mem_wmask <= trapM ? 4'b0 : rvfi_mem_wmask_M;
            rvfi_mem_wdata <= rvfi_mem_wdata_M;
            rvfi_mem_rdata <= (rvfi_mem_rmask_M != 4'b0) ? RD_data : 32'b0;
        end

        // Retirement order
        if (clr)             rvfi_order <= 64'd0;
        else if (rvfi_valid) rvfi_order <= rvfi_order + 64'd1;
        // The first instruction of a trap handler (rvfi_intr) is the one
        // retiring after an instruction that trapped or was followed by an
        // interrupt.
        if (clr)             rvfi_intr <= 1'b0;
        else if (rvfi_valid) rvfi_intr <= rvfi_trap | rvfi_intr_next;

    end

    // An instruction can sit in WB for several cycles while the data memory
    // stalls; it retires - is reported - in the cycle it leaves.
    assign rvfi_valid = rvfi_valid_W & ~StallW;

    // CSRs: each instruction's before and after (csr.sv), whole
    assign rvfi_csr_mstatus_rmask = '1;
    assign rvfi_csr_mstatus_wmask = '1;
    assign rvfi_csr_mie_rmask = '1;
    assign rvfi_csr_mie_wmask = '1;
    assign rvfi_csr_mtvec_rmask = '1;
    assign rvfi_csr_mtvec_wmask = '1;
    assign rvfi_csr_mscratch_rmask = '1;
    assign rvfi_csr_mscratch_wmask = '1;
    assign rvfi_csr_mepc_rmask = '1;
    assign rvfi_csr_mepc_wmask = '1;
    assign rvfi_csr_mcause_rmask = '1;
    assign rvfi_csr_mcause_wmask = '1;
    assign rvfi_csr_mtval_rmask = '1;
    assign rvfi_csr_mtval_wmask = '1;
    assign rvfi_csr_mip_rmask = '1;
    assign rvfi_csr_mip_wmask = '1;
    assign rvfi_csr_mcycle_rmask = '1;
    assign rvfi_csr_mcycle_wmask = '1;
    assign rvfi_csr_minstret_rmask = '1;
    assign rvfi_csr_minstret_wmask = '1;

    // WB: the register write. Registers x0 reads as zero in, and is never
    // written - RVFI reports both as register 0, value 0.
    assign rvfi_rs1_addr = rvfi_insn[19:15];
    assign rvfi_rs2_addr = rvfi_insn[24:20];
    assign rvfi_rd_addr  = (RegWriteW && RdW != 5'd0) ? RdW : 5'd0;
    assign rvfi_rd_wdata = (RegWriteW && RdW != 5'd0) ? ResultW : 32'b0;
`endif

endmodule
