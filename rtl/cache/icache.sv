/*
Instruction cache: WAYS-way (1, 2 or 4), LRU. Arrays read with IMemAddr,
tags compared against PCF; a miss stalls fetch and fills the victim way, the
missed word first (the bus wraps). Fetch goes on while the rest arrives:
a word is served from the array once it's been there a cycle, or from the
register holding the last one; other lines hit as usual, and another miss
waits for the fill to end. Then a cycle (SETTLE) while the new tag is read.
For fence.i, invalidate drops every line, in a cycle no fill is under way
(acknowledged by inv_ack).
*/
module icache #(

    parameter int XLEN       = 32,
    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16,
    parameter int WAYS       = 1

) (

    input  logic            clk,
    input  logic            rst,

    // core
    input  logic [XLEN-1:0] addr,   // IMemAddr
    output logic [31:0]     rdata,  // RD_instr
    output logic            stall,  // IMemStall

    // memory bus: line reads
    output logic            req_valid,
    input  logic            req_ready,
    output logic [XLEN-1:0] req_addr,
    input  logic            resp_valid,
    input  logic [XLEN-1:0] resp_data,

    // fence.i, from the data cache once memory holds its dirty lines
    input  logic            invalidate,
    output logic            inv_ack

);

    localparam int BOFF       = $clog2(XLEN / 8);   // byte-in-word bits
    localparam int LINE_WORDS = LINE_BYTES / (XLEN / 8);
    localparam int SETS       = BYTES / (LINE_BYTES * WAYS);
    localparam int OFF        = $clog2(LINE_BYTES); // byte-offset bits
    localparam int IDX        = $clog2(SETS);       // index bits
    localparam int WOFF       = OFF - BOFF;         // word-offset bits
    localparam int TAGW       = XLEN - OFF - IDX;
    localparam int WW         = WAYS > 1 ? $clog2(WAYS) : 1; // way-number bits

    if (SETS < 2) begin : g_bad
        $error("icache: BYTES must hold at least two sets of WAYS lines");
    end

    if (LINE_WORDS < 2) begin : g_bad_line
        $error("icache: LINE_BYTES must be at least two bus words");
    end

    // The arrays, one of each per way
    logic [XLEN-1:0] data_ram [WAYS][SETS*LINE_WORDS];
    logic [TAGW-1:0] tag_ram  [WAYS][SETS];
    logic [SETS-1:0] valid    [WAYS];

    // Lookup: every way read at the address given, compared the next cycle
    logic [XLEN-1:0] a_q;
    logic [XLEN-1:0] data_q  [WAYS];
    logic [TAGW-1:0] tag_q   [WAYS];
    logic [WAYS-1:0] valid_q, hits;
    logic [WW-1:0]   hit_way;

    always_ff @(posedge clk) begin
        a_q <= addr;
        for (int w = 0; w < WAYS; w++) begin
            data_q[w]  <= data_ram[w][addr[OFF+IDX-1:BOFF]];
            tag_q[w]   <= tag_ram[w][addr[OFF+IDX-1:OFF]];
            valid_q[w] <= valid[w][addr[OFF+IDX-1:OFF]];
        end
    end

    always_comb begin
        hit_way = '0;
        for (int w = 0; w < WAYS; w++) begin
            hits[w] = valid_q[w] && tag_q[w] == a_q[XLEN-1:OFF+IDX];
            if (hits[w]) hit_way = WW'(w);
        end
    end

    // Line fills
    typedef enum logic [1:0] { LOOKUP, FILL, SETTLE } state_t;
    state_t state;

    logic [XLEN-1-OFF:0] fill_line; // line address being filled
    logic [WW-1:0]       fill_way;  // 	and the way it goes into
    logic [WOFF-1:0]     beat;      // 	the word arriving next
    logic [WOFF-1:0]     count;     // 	words taken so far
    logic                fill_done;
    logic [WW-1:0]       victim;

    // Early restart: the words in the array when it was read, and the last
    // one to arrive
    logic [LINE_WORDS-1:0] got, got_q;
    logic                  last_v;
    logic [WOFF-1:0]       last_at;
    logic [XLEN-1:0]       last_data;

    logic [WOFF-1:0] a_word;
    logic            in_fill, from_last, from_fill, hit;

    assign a_word    = a_q[OFF-1:BOFF];
    assign in_fill   = state != LOOKUP && a_q[XLEN-1:OFF] == fill_line;
    assign from_last = in_fill && last_v && last_at == a_word;
    assign from_fill = in_fill && got_q[a_word];
    assign hit       = |hits || from_last || from_fill;

    // The hit's word, picked by the hits themselves (one-hot): the way
    // number would cost levels on fetch's longest path
    logic [XLEN-1:0] hit_data;

    always_comb begin
        hit_data = ({XLEN{from_last}} & last_data) | ({XLEN{from_fill && !from_last}} & data_q[fill_way]);
        for (int w = 0; w < WAYS; w++)
            hit_data |= {XLEN{hits[w]}} & data_q[w];
    end

    // The instruction: at XLEN 64, one half of the hit's word
    if (XLEN == 64) begin : g_half
        assign rdata = a_q[2] ? hit_data[XLEN-1 -: 32] : hit_data[31:0];
    end

    else begin : g_word
        assign rdata = hit_data;
    end

    assign stall     = !hit;
    assign req_valid = state == LOOKUP && !hit && !rst;
    assign req_addr  = {a_q[XLEN-1:BOFF], {BOFF{1'b0}}}; // the word wanted
    assign fill_done = state == FILL && resp_valid && count == WOFF'(LINE_WORDS - 1);
    assign inv_ack   = invalidate && state == LOOKUP;

    // Replacement: a hit, or the line just filled, becomes the most recent
    cache_lru #(.SETS(SETS), .WAYS(WAYS)) lru (

        .clk        ( clk                                              ),
        .rst        ( rst                                              ),
        .touch      ( (state == LOOKUP && |hits) || fill_done          ),
        .touch_set  ( fill_done ? fill_line[IDX-1:0] : a_q[OFF+IDX-1:OFF] ),
        .touch_way  ( fill_done ? fill_way : hit_way                   ),
        .victim_set ( a_q[OFF+IDX-1:OFF]                               ),
        .valid      ( valid_q                                          ),
        .victim     ( victim                                           )

    );

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= LOOKUP;
            for (int w = 0; w < WAYS; w++) valid[w] <= '0;

        end

        else begin

            // A fill taken in this cycle reads memory after fence.i's
            // write-backs, so the line it brings is current
            if (inv_ack)
                for (int w = 0; w < WAYS; w++) valid[w] <= '0;

            case (state)

                LOOKUP: if (req_valid && req_ready) begin
                    fill_line <= a_q[XLEN-1:OFF];
                    fill_way  <= victim;
                    beat      <= a_word;
                    count     <= '0;
                    got       <= '0;
                    // the victim's old line is going: no more hits on it
                    valid[victim][a_q[OFF+IDX-1:OFF]] <= 1'b0;
                    state     <= FILL;
                end

                FILL: if (resp_valid) begin
                    data_ram[fill_way][{fill_line[IDX-1:0], beat}] <= resp_data;
                    got[beat] <= 1'b1;
                    beat      <= beat + 1'b1;
                    count     <= count + 1'b1;
                    if (fill_done) begin
                        tag_ram[fill_way][fill_line[IDX-1:0]] <= fill_line[XLEN-1-OFF:IDX];
                        valid[fill_way][fill_line[IDX-1:0]]   <= 1'b1;
                        state <= SETTLE;
                    end
                end

                default: state <= LOOKUP; // SETTLE

            endcase

        end

        // read alongside the arrays: what they held of the fill at that edge
        got_q     <= state == FILL ? got : '0;
        last_v    <= state == FILL && resp_valid;
        last_at   <= beat;
        last_data <= resp_data;

    end

endmodule // icache
