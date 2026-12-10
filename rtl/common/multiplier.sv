/*
Multiplier (mul, mulh, mulhsu, mulhu). RV32, over EX and MEM: EX forms four
16x16 partial products and the sign correction (b and/or a off the high
word), MEM adds them; one a cycle. RV64 (mulw too) takes a second cycle in
EX (busy): sixteen partial products, then a carry-save reduction with the
correction, and MEM's one 128-bit add. Holds while the pipeline is frozen.
With RISCV_FORMAL_ALTOPS it computes riscv-formal's stand-in instead.
*/
module multiplier #(parameter int XLEN = 32) (

    input  logic            clk,
    input  logic            hold,    // the pipeline is frozen (a data-memory stall)
    input  logic            start,   // a multiply on the right path is in EX (RV64)

    // EX
    input  logic [XLEN-1:0] a,       // rs1
    input  logic [XLEN-1:0] b,       // rs2
    input  logic [1:0]      op,      // funct3[1:0]: mul, mulh, mulhsu, mulhu
    input  logic            word,    // mulw

    output logic            busy,    // the multiply in EX isn't done: stall
    // MEM: the result for the multiply that left EX last
    output logic [XLEN-1:0] result

);

    // RV64's second EX cycle: second is set while it runs
    logic second;

    if (XLEN == 64) begin : g_two

        assign busy = start && !second;

        always_ff @(posedge clk)
            if (!start)     second <= 1'b0;
            else if (!hold) second <= !second;

    end

    else begin : g_one

        assign busy   = 1'b0;
        assign second = 1'b0;

    end

`ifndef RISCV_FORMAL_ALTOPS

    localparam int H = XLEN / 2; // half an operand

    // ---- EX: the sign correction ----
    logic            a_signed, b_signed;
    logic [XLEN-1:0] from_b, from_a; // what comes off the high half

    assign a_signed = (op == 2'b01) || (op == 2'b10); // mulh, mulhsu
    assign b_signed = (op == 2'b01);                  // mulh

    assign from_b = (a_signed && a[XLEN-1]) ? b : '0;
    assign from_a = (b_signed && b[XLEN-1]) ? a : '0;

    if (XLEN == 32) begin : g_rv32

        logic [XLEN-1:0] ll_q, lh_q, hl_q, hh_q, correction_q;
        logic            high_q;

        always_ff @(posedge clk) begin

            if (!hold) begin
                ll_q         <= a[H-1:0]    * b[H-1:0];
                lh_q         <= a[H-1:0]    * b[XLEN-1:H];
                hl_q         <= a[XLEN-1:H] * b[H-1:0];
                hh_q         <= a[XLEN-1:H] * b[XLEN-1:H];
                correction_q <= from_b + from_a;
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

    end

    else begin : g_rv64

        // ---- EX, first cycle: 16x16 partial products, a[i] by b[j] ----
        logic [31:0] pp [4][4];
        logic [63:0] from_b_q, from_a_q;
        logic        high_q, word_q;

        always_ff @(posedge clk) begin

            if (!hold && !second) begin
                for (int i = 0; i < 4; i++)
                    for (int j = 0; j < 4; j++)
                        pp[i][j] <= a[16*i +: 16] * b[16*j +: 16];
                from_b_q <= from_b;
                from_a_q <= from_a;
            end

        end

        // ---- EX, second cycle: ten 128-bit terms down to two ----
        // The products, placed by weight 16 (i + j), in seven rows that
        // don't overlap themselves; then the correction, subtracted from the
        // high half (inverted, and 1 added for each)
        logic [127:0] term [10];

        assign term[0] = {pp[3][3], pp[2][2], pp[1][1], pp[0][0]};
        assign term[1] = {32'b0, pp[3][1], pp[2][0], 32'b0};
        assign term[2] = {32'b0, pp[1][3], pp[0][2], 32'b0};
        assign term[3] = {16'b0, pp[3][2], pp[2][1], pp[1][0], 16'b0};
        assign term[4] = {16'b0, pp[2][3], pp[1][2], pp[0][1], 16'b0};
        assign term[5] = {48'b0, pp[3][0], 48'b0};
        assign term[6] = {48'b0, pp[0][3], 48'b0};
        assign term[7] = {~from_b_q, 64'b0};
        assign term[8] = {~from_a_q, 64'b0};
        assign term[9] = {64'd2, 64'b0};

        // A carry-save adder: three numbers into a sum and a carry
        function automatic logic [255:0] csa(input logic [127:0] x, y, z);
            csa = {((x & y) | (x & z) | (y & z)) << 1, x ^ y ^ z};
        endfunction

        logic [127:0] s0, c0, s1, c1, s2, c2, s3, c3, s4, c4, s5, c5, s6, c6, sum, carry;

        always_comb begin
            {c0, s0}     = csa(term[0], term[1], term[2]);
            {c1, s1}     = csa(term[3], term[4], term[5]);
            {c2, s2}     = csa(term[6], term[7], term[8]);
            {c3, s3}     = csa(s0, c0, s1);
            {c4, s4}     = csa(c1, s2, c2);
            {c5, s5}     = csa(s3, c3, s4);
            {c6, s6}     = csa(s5, c5, c4);
            {carry, sum} = csa(s6, c6, term[9]);
        end

        logic [127:0] sum_q, carry_q;

        always_ff @(posedge clk) begin

            if (!hold && second) begin
                sum_q   <= sum;
                carry_q <= carry;
                high_q  <= (op != 2'b00);
                word_q  <= word;
            end

        end

        // ---- MEM: sum ----
        logic [127:0] product;

        assign product = sum_q + carry_q;
        assign result  = word_q ? 64'($signed(product[31:0])) :
                         high_q ? product[127:64] : product[63:0];

    end

`else

    // riscv-formal's stand-ins (its insns/insn_mul*.v)
    logic [XLEN-1:0] alt;

    always_comb begin
        case (op)
            2'b00:   alt = (a + b) ^ XLEN'(64'h2cdf52a55876063e); // mul
            2'b01:   alt = (a + b) ^ XLEN'(64'h15d01651f6583fb7); // mulh
            2'b10:   alt = (a - b) ^ XLEN'(64'hea3969edecfbe137); // mulhsu
            default: alt = (a + b) ^ XLEN'(64'hd13db50d949ce5e8); // mulhu
        endcase
    end

    logic [31:0] alt_w;
    assign alt_w = (a[31:0] + b[31:0]) ^ 32'h5876063e; // mulw

    // RV64 takes the operands in the first cycle, as the real one does, and
    // hands the result on at the end of the second
    if (XLEN == 64) begin : g_rv64

        logic [XLEN-1:0] first_q;

        always_ff @(posedge clk) begin
            if (!hold && !second) first_q <= word ? XLEN'($signed(alt_w)) : alt;
            if (!hold &&  second) result  <= first_q;
        end

    end

    else begin : g_rv32
        always_ff @(posedge clk) if (!hold) result <= alt;
    end

`endif

endmodule // Multiplier
