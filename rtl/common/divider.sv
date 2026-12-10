/*
Divider: a quotient bit a cycle on the magnitudes, signs restored; 34
cycles in EX, stalling what's behind (busy); dropping start abandons it.
Gives the ISA's results for x / 0 and -2^31 / -1. With RISCV_FORMAL_ALTOPS,
riscv-formal's stand-in, in 3 steps.
*/
module divider #(parameter int XLEN = 32) (

    input  logic            clk,
    input  logic            rst,
    input  logic            hold,    // the pipeline is frozen: a finished divide waits in DONE

    input  logic            start,   // a divide on the right path is in EX
    input  logic [XLEN-1:0] a,       // rs1: the dividend
    input  logic [XLEN-1:0] b,       // rs2: the divisor
    input  logic [1:0]      op,      // funct3[1:0]: div, divu, rem, remu

    output logic            busy,    // the divide in EX isn't done: stall
    output logic [XLEN-1:0] result   // the last divide's result, held

);

`ifdef RISCV_FORMAL_ALTOPS
    localparam int STEPS = 3;
`else
    localparam int STEPS = XLEN;
`endif

    localparam int CW = $clog2(XLEN) + 1; // the step count's bits

    typedef enum logic [1:0] { IDLE, RUN, DONE } state_t;

    state_t      state;
    logic [CW-1:0]   count;            // steps left in RUN
    logic [XLEN-1:0] divisor;            // |b|
    logic [XLEN-1:0] rem, quo;           // partial remainder, quotient bits shifting in
    logic            neg_quo, neg_rem;   // put the signs back
    logic            div_by_zero, want_rem;
`ifdef RISCV_FORMAL_ALTOPS
    logic [XLEN-1:0] a_q, b_q;
    logic [1:0]      op_q;
`endif

    assign busy = start && (state != DONE);

    // One step: shift the next dividend bit in; subtract the divisor if it fits
    logic [XLEN:0] shifted, diff;

    assign shifted = {rem, quo[XLEN-1]};
    assign diff    = shifted - {1'b0, divisor};

    // The result, signs restored.
    logic [XLEN-1:0] quotient, remainder;

    assign quotient  = div_by_zero ? '1 : (neg_quo ? -quo : quo);
    assign remainder = neg_rem ? -rem : rem;

    logic is_signed;
    assign is_signed = !op[0]; // div, rem

    always_ff @(posedge clk) begin

        if (rst || !start) begin

            state <= IDLE;

        end

        else begin

            case (state)

                IDLE: begin // a divide just came into EX: set up
                    divisor     <= (is_signed && b[XLEN-1]) ? -b : b;
                    quo         <= (is_signed && a[XLEN-1]) ? -a : a;
                    rem         <= '0;
                    neg_quo     <= is_signed && (a[XLEN-1] ^ b[XLEN-1]);
                    neg_rem     <= is_signed && a[XLEN-1];
                    div_by_zero <= (b == '0);
                    want_rem    <= op[1];
`ifdef RISCV_FORMAL_ALTOPS
                    a_q  <= a;
                    b_q  <= b;
                    op_q <= op;
`endif
                    count <= CW'(STEPS);
                    state <= RUN;
                end

                RUN: begin
                    if (!diff[XLEN]) begin // fits: subtract, quotient bit 1
                        rem <= diff[XLEN-1:0];
                        quo <= {quo[XLEN-2:0], 1'b1};
                    end

                    else begin
                        rem <= shifted[XLEN-1:0];
                        quo <= {quo[XLEN-2:0], 1'b0};
                    end
                    count <= count - CW'(1);
                    if (count == CW'(1)) state <= DONE;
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
