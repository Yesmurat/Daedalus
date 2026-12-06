// Test top: the core with instruction and data memories, and the SoC's
// peripherals (soc/soc_io.sv) for the timer and interrupts. Simulation only.

module top #(parameter [31:0] RESET_VECTOR = 32'h80000000) (

    input  logic        clk,
    input  logic        clr,
    output logic [31:0] WriteDataM,
    output logic [31:0] ALUResultM,
    output logic        MemWriteM,
    output logic [3:0]  byteEnable,
    output logic [31:0] PCF,

    // Outputs for external retirement/commit tracing (e.g. a golden-model
    // comparison harness) - not used by the core itself
    output logic        RegWriteW,
    output logic [4:0]  RdW,
    output logic [31:0] ResultW,
    output logic [31:0] PCPlus4W

);

    logic [31:0] RD_instr;
    logic [31:0] RD_data;

    logic [31:0] IMemAddr, DMemAddrE, DMemWDataE;
    logic        DMemWriteE, DMemReadE;
    logic [3:0]  DMemBEE;

    // The memories here always answer in a cycle, but can pretend not to:
    // +ISTALL=<percent> and +DSTALL=<percent> raise each memory's stall at
    // random (per +verilator+seed), to test the core's handling of slow
    // memory (see riscv.sv for the protocol). Default 0: no stalls.
    int unsigned istall_pct = 0, dstall_pct = 0;
    logic        IMemStall, DMemStall;
    logic [31:0] dmem_rd, io_rd;
    logic        io_sel_q;
    logic [63:0] mtime;
    logic        irq_timer, irq_software, irq_external;

    initial begin
        void'($value$plusargs("ISTALL=%d", istall_pct));
        void'($value$plusargs("DSTALL=%d", dstall_pct));
        IMemStall = 1'b0;
        DMemStall = 1'b0;
    end

    always_ff @(posedge clk) begin
        IMemStall <= ($urandom % 100) < istall_pct;
        DMemStall <= ($urandom % 100) < dstall_pct;
    end

    riscv #(.RESET_VECTOR(RESET_VECTOR)) riscv (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .RD_instr   ( RD_instr   ),
        .RD_data    ( RD_data    ),
        .IMemStall  ( IMemStall  ),
        .DMemStall  ( DMemStall  ),
        .irq_software ( irq_software ),
        .irq_timer    ( irq_timer    ),
        .irq_external ( irq_external ),
        .mtime        ( mtime        ),
        .IMemAddr   ( IMemAddr   ),
        .DMemAddrE  ( DMemAddrE  ),
        .DMemReadE  ( DMemReadE  ),
        .DMemWriteE ( DMemWriteE ),
        .DMemWDataE ( DMemWDataE ),
        .DMemBEE    ( DMemBEE    ),
        .PCF        ( PCF        ),
        .ALUResultM ( ALUResultM ),
        .WriteDataM ( WriteDataM ),
        .MemWriteM  ( MemWriteM  ),
        .byteEnable ( byteEnable ),
        .RegWriteW  ( RegWriteW  ),
        .RdW        ( RdW        ),
        .ResultW    ( ResultW    ),
        .PCPlus4W   ( PCPlus4W   )

    );

    imem im (

        .clk ( clk      ),
        .a   ( IMemAddr ),
        .rd  ( RD_instr )

    );

    dmem dm (

        .clk        ( clk        ),
        .en         ( ~DMemStall ), // an access is only taken when not stalling
        .we         ( DMemWriteE ),
        .byteEnable ( DMemBEE    ),
        .a          ( DMemAddrE  ),
        .wd         ( DMemWDataE ),
        .rd         ( dmem_rd    )

    );

    // The SoC's peripherals: a store to one also writes a DMEM word, as in
    // the SoC (dmem decodes only its low address bits), which the test
    // programs don't use.
    /* verilator lint_off PINCONNECTEMPTY */
    soc_io io (

        .clk          ( clk          ),
        .rst          ( clr          ),
        .take         ( ~DMemStall   ),
        .write        ( DMemWriteE   ),
        .addr         ( DMemAddrE    ),
        .wdata        ( DMemWDataE   ),
        .sel_q        ( io_sel_q     ),
        .rd           ( io_rd        ),
        .leds         (              ),
        .uart_tx_o    (              ),
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );
    /* verilator lint_on PINCONNECTEMPTY */

    assign RD_data = io_sel_q ? io_rd : dmem_rd;

endmodule
