/*
Divider: a quotient bit a cycle on the magnitudes, signs restored; XLEN + 2
cycles in EX (34 for RV64's W forms), stalling what's behind (busy);
dropping start abandons it. Gives the ISA's results for x / 0 and the most
negative number / -1. With RISCV_FORMAL_ALTOPS, riscv-formal's stand-in, in
3 steps.
*/
module divider #(parameter int XLEN = 32) (

    input  logic            clk,
    input  logic            rst,
    input  logic            hold,    // the pipeline is frozen: a finished divide waits in DONE

    input  logic            start,   // a divide on the right path is in EX
    input  logic [XLEN-1:0] a,       // rs1: the dividend
    input  logic [XLEN-1:0] b,       // rs2: the divisor
    input  logic [1:0]      op,      // funct3[1:0]: div, divu, rem, remu
    input  logic            word,    // RV64's divw ... remuw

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

    state_t          state;
    logic [CW-1:0]   count;              // steps left in RUN
    logic [XLEN-1:0] divisor;            // |b|
    logic [XLEN-1:0] rem, quo;           // partial remainder, quotient bits shifting in
    logic            neg_quo, neg_rem;   // put the signs back
    logic            div_by_zero, want_rem;
    logic            is_word, word_q;    // a W form: coming in, running
`ifdef RISCV_FORMAL_ALTOPS
    // riscv-formal's stand-ins (its insns/insn_div*.v)
    logic [XLEN-1:0] a_q, b_q, alt, mask;
    logic [1:0]      op_q;
    logic [31:0]     alt_w;

    always_comb begin
        case (op_q)
            2'b00:   mask = XLEN'(64'h29bbf66f7f8529ec); // div
            2'b01:   mask = XLEN'(64'h8c629acb10e8fd70); // divu
            2'b10:   mask = XLEN'(64'hf5b7d8538da68fa5); // rem
            default: mask = XLEN'(64'hbc4402413138d0e1); // remu
        endcase
    end

    assign alt   = (a_q - b_q) ^ mask;
    assign alt_w = (a_q[31:0] - b_q[31:0]) ^ mask[31:0];
`endif

    assign busy = start && (state != DONE);

    // One step: shift the next dividend bit in; subtract the divisor if it fits
    logic [XLEN:0] shifted, diff;

    assign shifted = {rem, quo[XLEN-1]};
    assign diff    = shifted - {1'b0, divisor};

    // The result, signs restored.
    logic [XLEN-1:0] quotient, remainder, answer, extended;

    assign quotient  = div_by_zero ? '1 : (neg_quo ? -quo : quo);
    assign remainder = neg_rem ? -rem : rem;
    assign answer    = want_rem ? remainder : quotient;

    if (XLEN == 64) begin : g_word_result
        assign extended = word_q ? XLEN'($signed(answer[31:0])) : answer;
    end

    else begin : g_full_result
        assign extended = answer;
    end

    logic is_signed;
    assign is_signed = !op[0]; // div, rem

    // The operands: a W form's low words, extended by their signedness
    logic [XLEN-1:0] x, y, x_mag;

    if (XLEN == 64) begin : g_word

        assign is_word = word;
        assign x       = !word ? a : is_signed ? XLEN'($signed(a[31:0])) : XLEN'(a[31:0]);
        assign y       = !word ? b : is_signed ? XLEN'($signed(b[31:0])) : XLEN'(b[31:0]);

    end

    else begin : g_full

        assign is_word = 1'b0;
        assign x       = a;
        assign y       = b;

    end

    assign x_mag = (is_signed && x[XLEN-1]) ? -x : x;

    always_ff @(posedge clk) begin

        if (rst || !start) begin

            state <= IDLE;

        end

        else begin

            case (state)

                IDLE: begin // a divide just came into EX: set up
                    divisor     <= (is_signed && y[XLEN-1]) ? -y : y;
                    // a W form's dividend starts at the top: 32 steps
                    quo         <= is_word ? x_mag << (XLEN - 32) : x_mag;
                    rem         <= '0;
                    neg_quo     <= is_signed && (x[XLEN-1] ^ y[XLEN-1]);
                    neg_rem     <= is_signed && x[XLEN-1];
                    div_by_zero <= (y == '0);
                    want_rem    <= op[1];
                    word_q      <= is_word;
`ifdef RISCV_FORMAL_ALTOPS
                    a_q   <= a;
                    b_q   <= b;
                    op_q  <= op;
                    count <= CW'(STEPS);
`else
                    count <= is_word ? CW'(32) : CW'(STEPS);
`endif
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
                    result <= extended;
`else
                    if (XLEN == 64 && word_q) result <= XLEN'($signed(alt_w));
                    else                      result <= alt;
`endif
                    state <= IDLE;
                end

            endcase

        end

    end

endmodule // Divider
