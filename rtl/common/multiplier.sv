// Multiplier for mul, mulh, mulhsu and mulhu: two pipeline stages, EX and
// MEM. One multiply can start every cycle; its result comes out in MEM, the
// cycle after its operands went in, alongside load data (see datapath.sv).
// While the pipeline is frozen (hold), it holds too, so the multiply in MEM
// keeps its partial products.
//
// EX splits the unsigned 32x32 product into four 16x16 partial products -
// small, shallow multipliers, which also fit iCE40 DSP blocks - and works
// out the sign correction. MEM adds them up:
//
//   a * b (unsigned) = hh << 32 + (lh + hl) << 16 + ll
//
// Signed operands: read as signed, a is a - 2^32 when its top bit is set, so
// the 64-bit product loses b << 32 (and a << 32 likewise for b, while the
// 2^64 term drops out). Only the high word changes: mulh/mulhsu subtract b
// and/or a from it.
//
// Formal builds with RISCV_FORMAL_ALTOPS compute riscv-formal's stand-in
// functions instead (rs1 +/- rs2, XORed with a constant per instruction), so
// its checks can prove the pipeline around the multiplier without having to
// reason about multiplication; the real arithmetic is checked by the test
// suites.
module multiplier (

    input  logic        clk,
    input  logic        hold,    // the pipeline is frozen (a data-memory stall)

    // EX
    input  logic [31:0] a,       // rs1
    input  logic [31:0] b,       // rs2
    input  logic [1:0]  op,      // funct3[1:0]: mul, mulh, mulhsu, mulhu

    // MEM: the result for the operands given a cycle ago
    output logic [31:0] result

);

`ifndef RISCV_FORMAL_ALTOPS

    // ---- EX: partial products and the sign correction ----
    logic        a_signed, b_signed;
    logic [31:0] correction;

    assign a_signed = (op == 2'b01) || (op == 2'b10); // mulh, mulhsu
    assign b_signed = (op == 2'b01);                  // mulh

    assign correction = ((a_signed && a[31]) ? b : 32'b0) +
                        ((b_signed && b[31]) ? a : 32'b0);

    logic [31:0] ll_q, lh_q, hl_q, hh_q, correction_q;
    logic        high_q;

    always_ff @(posedge clk) begin

        if (!hold) begin
            ll_q         <= a[15:0]  * b[15:0];
            lh_q         <= a[15:0]  * b[31:16];
            hl_q         <= a[31:16] * b[15:0];
            hh_q         <= a[31:16] * b[31:16];
            correction_q <= correction;
            high_q       <= (op != 2'b00);
        end

    end

    // ---- MEM: sum ----
    // One three-term add. (Adding lh and hl first invites FPGA synthesis to
    // fold that add into a DSP block's accumulator, taking lh's register
    // with it and leaving lh's multiply to plain logic.)
    logic [63:0] product;
    logic [31:0] high;

    assign product = {hh_q, ll_q} + {16'b0, lh_q, 16'b0} + {16'b0, hl_q, 16'b0};
    assign high    = product[63:32] - correction_q;
    assign result  = high_q ? high : product[31:0];

`else

    logic [31:0] alt;

    always_comb begin
        case (op)
            2'b00:   alt = (a + b) ^ 32'h5876063e; // mul
            2'b01:   alt = (a + b) ^ 32'hf6583fb7; // mulh
            2'b10:   alt = (a - b) ^ 32'hecfbe137; // mulhsu
            default: alt = (a + b) ^ 32'h949ce5e8; // mulhu
        endcase
    end

    always_ff @(posedge clk) if (!hold) result <= alt;

`endif

endmodule // Multiplier
