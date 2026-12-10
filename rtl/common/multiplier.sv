/*
Multiplier (mul, mulh, mulhsu, mulhu) over EX and MEM: EX forms four 16x16
partial products and the sign correction (b and/or a off the high word),
MEM adds them. One a cycle; holds while the pipeline is frozen. With
RISCV_FORMAL_ALTOPS it computes riscv-formal's stand-in instead.
*/
module multiplier #(parameter int XLEN = 32) (

    input  logic            clk,
    input  logic            hold,    // the pipeline is frozen (a data-memory stall)

    // EX
    input  logic [XLEN-1:0] a,       // rs1
    input  logic [XLEN-1:0] b,       // rs2
    input  logic [1:0]      op,      // funct3[1:0]: mul, mulh, mulhsu, mulhu

    // MEM: the result for the operands given a cycle ago
    output logic [XLEN-1:0] result

);

`ifndef RISCV_FORMAL_ALTOPS

    localparam int H = XLEN / 2; // a partial product's operand bits

    // ---- EX: partial products and the sign correction ----
    logic            a_signed, b_signed;
    logic [XLEN-1:0] correction;

    assign a_signed = (op == 2'b01) || (op == 2'b10); // mulh, mulhsu
    assign b_signed = (op == 2'b01);                  // mulh

    assign correction = ((a_signed && a[XLEN-1]) ? b : '0) +
                        ((b_signed && b[XLEN-1]) ? a : '0);

    logic [XLEN-1:0] ll_q, lh_q, hl_q, hh_q, correction_q;
    logic            high_q;

    always_ff @(posedge clk) begin

        if (!hold) begin
            ll_q         <= a[H-1:0]    * b[H-1:0];
            lh_q         <= a[H-1:0]    * b[XLEN-1:H];
            hl_q         <= a[XLEN-1:H] * b[H-1:0];
            hh_q         <= a[XLEN-1:H] * b[XLEN-1:H];
            correction_q <= correction;
            high_q       <= (op != 2'b00);
        end

    end

    // ---- MEM: sum ----
    // One three-term add.
    logic [2*XLEN-1:0] product;
    logic [XLEN-1:0]   high;

    assign product = {hh_q, ll_q} + {{H{1'b0}}, lh_q, {H{1'b0}}} + {{H{1'b0}}, hl_q, {H{1'b0}}};
    assign high    = product[2*XLEN-1:XLEN] - correction_q;
    assign result  = high_q ? high : product[XLEN-1:0];

`else

    logic [XLEN-1:0] alt;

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
