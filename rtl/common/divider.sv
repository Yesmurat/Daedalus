/*
Divider: a quotient bit a cycle on the magnitudes, signs restored; 34
cycles in EX, stalling what's behind (busy); dropping start abandons it.
Gives the ISA's results for x / 0 and -2^31 / -1. With RISCV_FORMAL_ALTOPS,
riscv-formal's stand-in, in 3 steps.
*/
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

    // One step: shift the next dividend bit in; subtract the divisor if it fits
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

        end

        else begin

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
                    end

                    else begin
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
