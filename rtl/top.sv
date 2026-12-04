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
    logic        DMemWriteE;
    logic [3:0]  DMemBEE;

    riscv #(.RESET_VECTOR(RESET_VECTOR)) riscv (

        .clk        ( clk        ),
        .clr        ( clr        ),
        .RD_instr   ( RD_instr   ),
        .RD_data    ( RD_data    ),
        .IMemAddr   ( IMemAddr   ),
        .DMemAddrE  ( DMemAddrE  ),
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
        .we         ( DMemWriteE ),
        .byteEnable ( DMemBEE    ),
        .a          ( DMemAddrE  ),
        .wd         ( DMemWDataE ),
        .rd         ( RD_data    )

    );

endmodule
