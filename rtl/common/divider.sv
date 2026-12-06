// Divider for div, divu, rem and remu: iterative, one quotient bit per
// cycle, on the operands' magnitudes, with the signs put back at the end.
//
// A divide sits in EX while this runs: `busy` stalls everything behind it
// and leaves bubbles going into MEM (see hazard.sv). The cycle it comes into
// EX it starts, then takes STEPS cycles, then a last cycle in which it isn't
// busy and moves on to MEM - with the result registered as it goes, for MEM
// to pick up (see datapath.sv). 34 cycles in EX in all.
//
// `start` must only be high for a divide that's on the right path; if it
// drops before the divide finishes (the divide was squashed), the divider
// goes back to idle.
//
// Division by zero gives all ones for the quotient and the dividend for the
// remainder, and the one overflow, -2^31 / -1, gives -2^31 remainder 0, as
// the ISA has it - both fall out of the magnitude division, except that a
// quotient by zero must not be negated.
//
// Formal builds with RISCV_FORMAL_ALTOPS compute riscv-formal's stand-in
// functions instead (rs1 - rs2, XORed with a constant per instruction), and
// take 3 steps instead of 32, so a divide can finish inside the proofs'
// depth; the state machine is the same. The real arithmetic and latency are
// checked by the test suites.
module divider (

    input  logic        clk,
    input  logic        rst,
    input  logic        hold,    // the pipeline is frozen: a finished divide waits in DONE

    input  logic        start,   // a divide on the right path is in EX
    input  logic [31:0] a,       // rs1: the dividend
    input  logic [31:0] b,       // rs2: the divisor
    input  logic [1:0]  op,      // funct3[1:0]: div, divu, rem, remu

    output logic        busy,    // the divide in EX isn't done: stall
    output logic [31:0] result   // the last divide's result, held

);

`ifdef RISCV_FORMAL_ALTOPS
    localparam int STEPS = 3;
`else
    localparam int STEPS = 32;
`endif

    typedef enum logic [1:0] { IDLE, RUN, DONE } state_t;

    state_t      state;
    logic [5:0]  count;              // steps left in RUN
    logic [31:0] divisor;            // |b|
    logic [31:0] rem, quo;           // partial remainder, quotient bits shifting in
    logic        neg_quo, neg_rem;   // put the signs back
    logic        div_by_zero, want_rem;
`ifdef RISCV_FORMAL_ALTOPS
    logic [31:0] a_q, b_q;
    logic [1:0]  op_q;
`endif

    assign busy = start && (state != DONE);

    // One step: shift the next dividend bit into the partial remainder and
    // subtract the divisor if it fits.
    logic [32:0] shifted, diff;

    assign shifted = {rem, quo[31]};
    assign diff    = shifted - {1'b0, divisor};

    // The result, signs restored.
    logic [31:0] quotient, remainder;

    assign quotient  = div_by_zero ? 32'hffffffff : (neg_quo ? -quo : quo);
    assign remainder = neg_rem ? -rem : rem;

    logic is_signed;
    assign is_signed = !op[0]; // div, rem

    always_ff @(posedge clk) begin

        if (rst || !start) begin

            state <= IDLE;

        end else begin

            case (state)

                IDLE: begin // a divide just came into EX: set up
                    divisor     <= (is_signed && b[31]) ? -b : b;
                    quo         <= (is_signed && a[31]) ? -a : a;
                    rem         <= 32'b0;
                    neg_quo     <= is_signed && (a[31] ^ b[31]);
                    neg_rem     <= is_signed && a[31];
                    div_by_zero <= (b == 32'b0);
                    want_rem    <= op[1];
`ifdef RISCV_FORMAL_ALTOPS
                    a_q  <= a;
                    b_q  <= b;
                    op_q <= op;
`endif
                    count <= 6'(STEPS);
                    state <= RUN;
                end

                RUN: begin
                    if (!diff[32]) begin // fits: subtract, quotient bit 1
                        rem <= diff[31:0];
                        quo <= {quo[30:0], 1'b1};
                    end else begin
                        rem <= shifted[31:0];
                        quo <= {quo[30:0], 1'b0};
                    end
                    count <= count - 6'd1;
                    if (count == 6'd1) state <= DONE;
                end

                default: if (!hold) begin // DONE: the divide moves on to MEM, its result with it
`ifndef RISCV_FORMAL_ALTOPS
                    result <= want_rem ? remainder : quotient;
`else
                    case (op_q)
                        2'b00:   result <= (a_q - b_q) ^ 32'h7f8529ec; // div
                        2'b01:   result <= (a_q - b_q) ^ 32'h10e8fd70; // divu
                        2'b10:   result <= (a_q - b_q) ^ 32'h8da68fa5; // rem
                        default: result <= (a_q - b_q) ^ 32'h3138d0e1; // remu
                    endcase
`endif
                    state <= IDLE;
                end

            endcase

        end

    end

endmodule // Divider
