/*
Test top: the core with one RAM for instructions and data (64 KB at
0x8000_0000), and the SoC's peripherals (soc/soc_io.sv, 0x4xxx_xxxx) for
the timer and interrupts. Simulation only.
*/

module top #(

    parameter int        XLEN         = 64,
    parameter [XLEN-1:0] RESET_VECTOR = XLEN'(32'h80000000)

) (

    input  logic              clk,
    input  logic              clr,
    output logic [XLEN-1:0]   WriteDataM,
    output logic [XLEN-1:0]   ALUResultM,
    output logic              MemWriteM,
    output logic [XLEN/8-1:0] byteEnable,
    output logic [XLEN-1:0]   PCF,

    // For retirement tracing (e.g. against Spike)
    output logic              RegWriteW,
    output logic [4:0]        RdW,
    output logic [XLEN-1:0]   ResultW,
    output logic [XLEN-1:0]   PCPlus4W

);

    logic [31:0]     RD_instr;
    logic [XLEN-1:0] RD_data;

    logic [XLEN-1:0]   IMemAddr, DMemAddrE, DMemWDataE, io_wdata;
    logic              DMemWriteE, DMemReadE;
    logic [XLEN/8-1:0] DMemBEE;

    // +ISTALL=/+DSTALL=<percent> make the memories stall at random, to test
    // the core with slow memory (default 0)
    int unsigned            istall_pct = 0, dstall_pct = 0;
    logic                   IMemStall, DMemStall;
    logic        [XLEN-1:0] ram_rd, io_rd;
    logic                   io_e, io_sel_q, io_err_q, access_q;
    logic        [63:0]     mtime;
    logic                   irq_timer, irq_software, irq_external;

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

    riscv #(.XLEN(XLEN), .RESET_VECTOR(RESET_VECTOR)) riscv (

        .clk          ( clk                 ),
        .clr          ( clr                 ),
        .RD_instr     ( RD_instr            ),
        .RD_data      ( RD_data             ),
        .DMemFault    ( io_err_q & access_q ), // a peripheral access outside the map
        .IMemFault    ( 1'b0                ), // one RAM: every fetch is answered
        .IMemStall    ( IMemStall           ),
        .DMemStall    ( DMemStall           ),
        .irq_software ( irq_software        ),
        .irq_timer    ( irq_timer           ),
        .irq_external ( irq_external        ),
        .mtime        ( mtime               ),
        .IMemAddr     ( IMemAddr            ),
        .DMemAddrE    ( DMemAddrE           ),
        .DMemReadE    ( DMemReadE           ),
        /* verilator lint_off PINCONNECTEMPTY */
        .DMemFenceIE  (           ), // one memory: nothing for fence.i to do
        /* verilator lint_on PINCONNECTEMPTY */
        .DMemWriteE   ( DMemWriteE ),
        .DMemWDataE   ( DMemWDataE ),
        .DMemBEE      ( DMemBEE    ),
        .PCF          ( PCF        ),
        .ALUResultM   ( ALUResultM ),
        .WriteDataM   ( WriteDataM ),
        .MemWriteM    ( MemWriteM  ),
        .byteEnable   ( byteEnable ),
        .RegWriteW    ( RegWriteW  ),
        .RdW          ( RdW        ),
        .ResultW      ( ResultW    ),
        .PCPlus4W     ( PCPlus4W   )

    );

    // The access in EX is a peripheral's: RAM doesn't take it
    assign io_e = DMemAddrE[XLEN-1:28] == (XLEN-28)'(4'h4);

    ram #(.XLEN(XLEN), .DEPTH(16384)) mem (

        .clk        ( clk                ),
        .ia         ( IMemAddr           ),
        .ird        ( RD_instr           ),
        .en         ( ~DMemStall         ),  // an access is only taken when not stalling
        .we         ( DMemWriteE & ~io_e ),
        .byteEnable ( DMemBEE            ),
        .a          ( DMemAddrE          ),
        .wd         ( DMemWDataE         ),
        .rd         ( ram_rd             )

    );

    store_lanes #(.XLEN(XLEN)) io_lanes (.wdata(DMemWDataE), .be(DMemBEE), .lanes(io_wdata));

    /* verilator lint_off PINCONNECTEMPTY */
    soc_io #(.XLEN(XLEN)) io (

        .clk          ( clk          ),
        .rst          ( clr          ),
        .take         ( ~DMemStall   ),
        .write        ( DMemWriteE   ),
        .addr         ( DMemAddrE    ),
        .wdata        ( io_wdata     ),
        .be           ( DMemBEE      ),
        .sel_q        ( io_sel_q     ),
        .err_q        ( io_err_q     ),
        .rd           ( io_rd        ),
        .leds         (              ),
        .uart_tx_o    (              ),
        .mtime        ( mtime        ),
        .irq_timer    ( irq_timer    ),
        .irq_software ( irq_software ),
        .irq_external ( irq_external )

    );
    /* verilator lint_on PINCONNECTEMPTY */

    assign RD_data = io_sel_q ? io_rd : ram_rd;

    // The instruction in MEM is a load or store (soc_io registers every address)
    always_ff @(posedge clk)
        if (clr)             access_q <= 1'b0;
        else if (~DMemStall) access_q <= DMemReadE | DMemWriteE;

endmodule // top
