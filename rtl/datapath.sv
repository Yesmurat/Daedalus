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

    // Memory ports, addressed a cycle ahead so both memories can be
    // synchronous-read (FPGA block RAM): the instruction memory gets the PC
    // IF will hold next cycle, and the data memory is read and written from
    // EX, so load data is ready in MEM. A store writes from EX safely: the
    // only thing that can still cancel it there is a redirect from MEM
    // (PCSrcM), which is already a flop.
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
    output logic        PCSrcM,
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
    output logic [31:0] rvfi_mem_wdata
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

    // PC mux. Fetch goes on to PC+4, or to the target of a branch or jump
    // predicted taken in IF (see branch_predict.sv) - unless a mispredicted
    // branch or a jalr in MEM redirects it (PCSrcM), which takes priority:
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
        .update          ( BranchE & ~PCSrcM ),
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
        .d1 ( PCTargetM ),
        .s  ( PCSrcM    ),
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
    logic [31:0] RD1E, RD2E;
    logic [31:0] PCPlus4E;

    logic [31:0] SrcAE, SrcBE;
    logic [31:0] WriteDataE;
    logic [31:0] SrcAE_input1;
    logic [31:0] ALUResultE;

    logic [1:0] ForwardAE, ForwardBE;
    logic [1:0] ResultSrcE;
    logic       MemWriteE, MemReadE, JumpE;
    logic [3:0] ALUControlE;
    logic       ALUSrcE;
    logic       SrcAsrcE;
    logic [2:0] funct3E;
    logic       jumpRegE;
    logic       predTakenE;
    logic       MulE, DivE;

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

        // Datapath inputs & outputs
        .RD1         ( RD1          ),
        .RD2         ( RD2          ),
        .PCD         ( PCD          ),
        .ForwardAD   ( ForwardAD    ),
        .ForwardBD   ( ForwardBD    ),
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
    logic        PCSrcE;
    logic [31:0] RedirectE;
    assign PCSrcE    = (BranchE & (branchTakenE ^ predTakenE)) | (JumpE & jumpRegE);
    assign RedirectE = (BranchE & ~branchTakenE) ? PCPlus4E : PCTargetE;
    assign ResultNotALUE = |ResultSrcE; // load, PC+4 (jal/jalr) or imm (lui)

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
        .start  ( DivE & ~PCSrcM & ~clr   ),
        .a      ( SrcAE_input1            ),
        .b      ( WriteDataE              ),
        .op     ( funct3E[1:0]            ),
        .busy   ( DivBusyE                ),
        .result ( DivResult               )

    );

    // Data memory access from EX (see the port list). A store in EX is
    // squashed while a redirect is under way, exactly as EXMEMregister
    // squashes it on entry to MEM, and nothing writes during reset.
    assign DMemAddrE  = ALUResultE;
    assign DMemWriteE = MemWriteE & ~PCSrcM & ~clr;
    assign DMemReadE  = MemReadE & ~PCSrcM & ~clr;
    assign DMemWDataE = WriteDataE;
    assign DMemBEE    = store_byte_enable(funct3E, ALUResultE[1:0]);

    // ----------------------------------------------------------------
    // Memory (MEM) stage
    logic [31:0] PCPlus4M;
    logic [2:0]  funct3M;

    logic [1:0] ResultSrcM;
    logic       MulM, DivM;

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

        // MEM stage control signals
        .RegWriteM  ( RegWriteM  ),
        .ResultSrcM ( ResultSrcM ),
        .MemWriteM  ( MemWriteM  ),
        .funct3M    ( funct3M    ),
        .PCSrcM     ( PCSrcM     ),
        .MulM       ( MulM       ),
        .DivM       ( DivM       ),

        // Datapath inputs & outputs
        .ALUResultE ( ALUResultE ),
        .WriteDataE ( WriteDataE ),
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
    assign MemResultM = MulM ? MulResultM : DivM ? DivResult : load_data;

    // ----------------------------------------------------------------
    // Register file writeback (WB) stage
    logic [31:0] ALUResultW;
    logic [31:0] ReadDataW;
    logic [31:0] ImmExtW;
    logic [1:0]  ResultSrcW;

    MEMWBregister wbreg (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .en         ( ~StallW    ),

        // MEM stage control signals
        .RegWriteM  ( RegWriteM  ),
        .ResultSrcM ( ResultSrcM ),

        // WB stage control signals
        .RegWriteW  ( RegWriteW  ),
        .ResultSrcW ( ResultSrcW ),

        // Datapath inputs & outputs
        .ALUResultM ( ALUResultM ),
        .load_data  ( MemResultM ),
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

    logic        rvfi_valid_E, rvfi_valid_M, rvfi_valid_W;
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
            rvfi_valid_M     <= rvfi_valid_E & ~PCSrcM & ~FlushM;
            rvfi_insn_M      <= rvfi_insn_E;
            rvfi_pc_M        <= PCE;
            rvfi_pc_wdata_M  <= rvfi_pc_wdata_E;
            rvfi_rs1_rdata_M <= rvfi_rs1_E;
            rvfi_rs2_rdata_M <= rvfi_rs2_E;
            rvfi_mem_addr_M  <= (is_load_E | MemWriteE) ? {ALUResultE[31:2], 2'b00} : 32'b0;
            rvfi_mem_rmask_M <= is_load_E ? load_byte_mask(funct3E, ALUResultE[1:0]) : 4'b0;
            rvfi_mem_wmask_M <= MemWriteE ? DMemBEE : 4'b0;
            rvfi_mem_wdata_M <= MemWriteE ? rvfi_mem_wdata_E : 32'b0;
        end

        // MEM -> WB
        if (clr) rvfi_valid_W <= 1'b0;
        else if (!StallW) begin
            rvfi_valid_W   <= rvfi_valid_M;
            rvfi_insn      <= rvfi_insn_M;
            rvfi_pc_rdata  <= rvfi_pc_M;
            rvfi_pc_wdata  <= rvfi_pc_wdata_M;
            rvfi_rs1_rdata <= rvfi_rs1_rdata_M;
            rvfi_rs2_rdata <= rvfi_rs2_rdata_M;
            rvfi_mem_addr  <= rvfi_mem_addr_M;
            rvfi_mem_rmask <= rvfi_mem_rmask_M;
            rvfi_mem_wmask <= rvfi_mem_wmask_M;
            rvfi_mem_wdata <= rvfi_mem_wdata_M;
            rvfi_mem_rdata <= (rvfi_mem_rmask_M != 4'b0) ? RD_data : 32'b0;
        end

        // Retirement order
        if (clr)             rvfi_order <= 64'd0;
        else if (rvfi_valid) rvfi_order <= rvfi_order + 64'd1;

    end

    // An instruction can sit in WB for several cycles while the data memory
    // stalls; it retires - is reported - in the cycle it leaves.
    assign rvfi_valid = rvfi_valid_W & ~StallW;

    // WB: the register write. Registers x0 reads as zero in, and is never
    // written - RVFI reports both as register 0, value 0.
    assign rvfi_rs1_addr = rvfi_insn[19:15];
    assign rvfi_rs2_addr = rvfi_insn[24:20];
    assign rvfi_rd_addr  = (RegWriteW && RdW != 5'd0) ? RdW : 5'd0;
    assign rvfi_rd_wdata = (RegWriteW && RdW != 5'd0) ? ResultW : 32'b0;
`endif

endmodule
