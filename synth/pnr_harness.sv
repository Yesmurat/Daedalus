// Timing harness for place-and-route (`make pnr`) - synthesis only, never
// simulated.
//
// The core has 237 I/O bits (both memory buses plus the trace ports), more
// than any iCE40 package has pins, so it can't be placed bare. This wraps it
// in registers that need just four pins: a shift chain fed from `din` drives
// the 64 input bits, and every output bit is registered and XOR-reduced into
// `dout` - which keeps all of the core's logic observable, so none of it is
// optimized away.
//
// Registering both sides means the reported Fmax is the core's own
// register-to-register speed. RD_instr/RD_data arrive straight from flops,
// as from a memory with registered read data (like iCE40 block RAM) - the
// time a real memory would add between PCF/ALUResultM and those buses
// isn't modeled.
module pnr_harness (

    input  logic clk,
    input  logic rst,
    input  logic din,
    output logic dout

);

    // Inputs: one 64-bit shift chain, split across both read-data buses.
    logic [63:0] in_q;
    logic        clr_q;

    always_ff @(posedge clk) begin
        in_q  <= {in_q[62:0], din};
        clr_q <= rst;
    end

    logic [31:0] PCF, ALUResultM, WriteDataM, ResultW, PCPlus4W;
    logic        MemWriteM, RegWriteW;
    logic [3:0]  byteEnable;
    logic [4:0]  RdW;

    riscv core (

        .clk        ( clk         ),
        .clr        ( clr_q       ),
        .RD_instr   ( in_q[31:0]  ),
        .RD_data    ( in_q[63:32] ),
        .PCF        ( PCF         ),
        .ALUResultM ( ALUResultM  ),
        .WriteDataM ( WriteDataM  ),
        .MemWriteM  ( MemWriteM   ),
        .byteEnable ( byteEnable  ),
        .RegWriteW  ( RegWriteW   ),
        .RdW        ( RdW         ),
        .ResultW    ( ResultW     ),
        .PCPlus4W   ( PCPlus4W    )

    );

    // Outputs: register every bit, then XOR-reduce in two registered stages
    // so the reduction tree itself stays off the critical path.
    localparam int OUT_W = 32*5 + 1 + 1 + 4 + 5;
    localparam int CHUNK = (OUT_W + 15) / 16;
    localparam int PAD_W = 16 * CHUNK; // out_q zero-padded to 16 equal slices

    logic [PAD_W-1:0] out_q;
    logic [15:0]      xor_q;

    always_ff @(posedge clk) begin
        out_q <= PAD_W'({PCF, ALUResultM, WriteDataM, ResultW, PCPlus4W,
                         MemWriteM, RegWriteW, byteEnable, RdW});
        for (int i = 0; i < 16; i++)
            xor_q[i] <= ^out_q[i*CHUNK +: CHUNK];
        dout <= ^xor_q;
    end

endmodule
