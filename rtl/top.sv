// top module combines riscv with data and instruction memories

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
        .rd         ( RD_data    )

    );

endmodule
