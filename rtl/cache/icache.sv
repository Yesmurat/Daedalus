/*
Instruction cache: WAYS-way (1, 2 or 4), LRU. Arrays read with IMemAddr,
tags compared against PCF; a miss stalls fetch and fills the victim way, the
missed word first (the bus wraps). Fetch goes on while the rest arrives:
a word is served from the array once it's been there a cycle, or from the
register holding the last one; other lines hit as usual, and another miss
waits for the fill to end. Then a cycle (SETTLE) while the new tag is read.
Without EARLY_RESTART, fetch waits for the whole line instead.

PREFETCH (off by default: with one bus transaction at a time it costs more
than it saves): after a miss, the next line is read into a buffer, behind every
other request. A miss on that line is filled from the buffer - no memory
access, the same early restart - and then the line after it is read. Not
across a 4 KB boundary, into what may not be memory.

For fence.i, invalidate drops every line and the buffer, in a cycle no fill
is under way (acknowledged by inv_ack).

Memory is below 2^PABITS: tags hold those bits alone, and a fetch from
above is refused (fault, with rdata: an instruction access fault), with no
fill.
*/
module icache #(

    parameter int XLEN       = 64,
    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16,
    parameter int WAYS          = 1,
    parameter bit EARLY_RESTART = 1'b1,
    parameter bit PREFETCH      = 1'b0, // measured: slower here (docs/performance.md)
    parameter int PABITS        = 32    // physical address bits

) (

    input  logic            clk,
    input  logic            rst,

    // core
    input  logic [XLEN-1:0] addr,   // IMemAddr
    output logic [31:0]     rdata,  // RD_instr
    output logic            stall,  // IMemStall
    output logic            fault,  // IMemFault: refused, above memory

    // memory bus: line reads
    output logic            req_valid,
    input  logic            req_ready,
    output logic            req_prefetch, // 	not wanted yet: others go first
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
    localparam int TAGW       = PABITS - OFF - IDX;
    localparam int WW         = WAYS > 1 ? $clog2(WAYS) : 1; // way-number bits

    if (SETS < 2) begin : g_bad
        $error("icache: BYTES must hold at least two sets of WAYS lines");
    end

    if (LINE_WORDS < 2) begin : g_bad_line
        $error("icache: LINE_BYTES must be at least two bus words");
    end

    // The arrays, one of each per way
    // The data and tag arrays: RAMs, every way side by side (cache_ram.sv);
    // the valid bits flops, as fence.i clears them all at once
    logic [SETS-1:0] valid    [WAYS];

    // Lookup: every way read at the address given, compared the next cycle
    logic [XLEN-1:0] a_q;
    logic [XLEN-1:0] data_q  [WAYS];
    logic [TAGW-1:0] tag_q   [WAYS];
    logic [WAYS-1:0] valid_q, hits;
    logic [WW-1:0]   hit_way;

    logic [WAYS-1:0] data_we, tag_we;
    logic [XLEN-1:0] data_wd;
    logic [TAGW-1:0] tag_wd;

    // a RAM per way, each array's ways stacked in the chip
    for (genvar w = 0; w < WAYS; w++) begin : g_way

        cache_ram #(.WORDS(SETS*LINE_WORDS), .BITS(XLEN), .MASK(XLEN)) data_ram (

            .clk    ( clk                         ),
            .we     ( data_we[w]                  ),
            .addr_w ( {fill_line[IDX-1:0], beat}  ),
            .wdata  ( data_wd                     ),
            .addr_r ( addr[OFF+IDX-1:BOFF]        ),
            .rdata  ( data_q[w]                   )

        );

        cache_ram #(.WORDS(SETS), .BITS(TAGW), .MASK(TAGW)) tag_ram (

            .clk    ( clk                         ),
            .we     ( tag_we[w]                   ),
            .addr_w ( fill_line[IDX-1:0]          ),
            .wdata  ( tag_wd                      ),
            .addr_r ( addr[OFF+IDX-1:OFF]         ),
            .rdata  ( tag_q[w]                    )

        );

    end

    always_ff @(posedge clk) begin
        a_q <= addr;
        for (int w = 0; w < WAYS; w++)
            valid_q[w] <= valid[w][addr[OFF+IDX-1:OFF]];
    end

    always_comb begin
        hit_way = '0;
        for (int w = 0; w < WAYS; w++) begin
            hits[w] = valid_q[w] && tag_q[w] == a_q[PABITS-1:OFF+IDX];
            if (hits[w]) hit_way = WW'(w);
        end
    end

    // Line fills
    typedef enum logic [1:0] { LOOKUP, FILL, SETTLE } state_t;
    state_t state;

    logic [PABITS-1-OFF:0] fill_line; // line address being filled
    logic [WW-1:0]         fill_way;  // 	and the way it goes into
    logic [WOFF-1:0]       beat;      // 	the word arriving next
    logic [WOFF-1:0]       count;     // 	words taken so far
    logic                  fill_done;
    logic [WW-1:0]         victim;

    // Early restart: the words written, and the last one to arrive - which
    // the array's read, at the same edge, didn't see yet
    logic [LINE_WORDS-1:0] got;
    logic                  last_v;
    logic [WOFF-1:0]       last_at;
    logic [XLEN-1:0]       last_data;

    // The next-line buffer
    logic [PABITS-1-OFF:0] pb_line;
    logic [XLEN-1:0]       pb_data [LINE_WORDS];
    logic [LINE_WORDS-1:0] pb_got;
    logic [WOFF-1:0]       pb_beat;
    logic                  pb_valid; // it holds, or is to hold, pb_line
    logic                  pf_want;  // 	not asked for yet
    logic                  pf_busy;  // 	on its way
    logic                  from_pb;  // the fill under way takes its words from it

    logic [WOFF-1:0] a_word;
    logic            in_fill, from_last, from_fill, far, hit;

    assign a_word    = a_q[OFF-1:BOFF];
    assign in_fill   = EARLY_RESTART && state != LOOKUP && a_q[PABITS-1:OFF] == fill_line;
    assign from_last = in_fill && last_v && last_at == a_word;
    assign from_fill = in_fill && got[a_word];
    // above memory: answered at once, refused
    assign far       = |a_q[XLEN-1:PABITS];
    assign hit       = |hits || from_last || from_fill || far;
    assign fault     = far;

    // The hit's word, picked by the hits themselves (one-hot): the way
    // number would cost levels on fetch's longest path
    logic [XLEN-1:0] hit_data;

    always_comb begin
        hit_data = ({XLEN{from_last}} & last_data) | ({XLEN{from_fill && !from_last}} & data_q[fill_way]);
        for (int w = 0; w < WAYS; w++)
            hit_data |= {XLEN{hits[w]}} & data_q[w];
    end

    // The instruction: one half of the hit's word
    assign rdata = a_q[2] ? hit_data[XLEN-1 -: 32] : hit_data[31:0];

    // A miss: the buffer has the line, or memory is asked
    logic miss, in_buffer, demand, prefetch;

    assign miss      = state == LOOKUP && !hit;
    assign in_buffer = PREFETCH && pb_valid && !pf_want && !invalidate && pb_line == a_q[PABITS-1:OFF];
    assign demand    = miss && !in_buffer;
    // as soon as the bus is free: in SETTLE, straight after a fill
    assign prefetch  = PREFETCH && pf_want && !pf_busy && !demand && state != FILL;

    assign stall        = !hit || (!EARLY_RESTART && state != LOOKUP);
    assign req_valid    = (demand || prefetch) && !rst;
    assign req_prefetch = !demand;
    // a fill starts at the word wanted, if fetch is to go on with it
    assign req_addr     = !demand       ? XLEN'({pb_line, {OFF{1'b0}}})
                        : EARLY_RESTART ? XLEN'({a_q[PABITS-1:BOFF], {BOFF{1'b0}}})
                        :                 XLEN'({a_q[PABITS-1:OFF], {OFF{1'b0}}});
    assign inv_ack      = invalidate && state == LOOKUP;

    // The fill's next word: from the bus, or from the buffer when it has it
    logic            take;
    logic [XLEN-1:0] take_data;

    assign take      = state == FILL && (from_pb ? pb_got[beat] : resp_valid);
    assign take_data = from_pb ? pb_data[beat] : resp_data;
    assign fill_done = take && count == WOFF'(LINE_WORDS - 1);

    // The line after the one named, if it's in the same 4 KB
    logic [PABITS-1-OFF:0] after;
    logic                  after_ok;

    assign after    = (miss ? a_q[PABITS-1:OFF] : fill_line) + 1'b1;
    assign after_ok = after[11-OFF:0] != '0;

    // The fill's word into its way, and at the end its tag
    always_comb
        for (int w = 0; w < WAYS; w++) begin
            data_we[w] = take && fill_way == WW'(w);
            tag_we[w]  = fill_done && fill_way == WW'(w);
        end

    assign data_wd = take_data;
    assign tag_wd  = fill_line[PABITS-1-OFF:IDX];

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

                LOOKUP: if (miss && (in_buffer || (req_valid && req_ready))) begin
                    fill_line <= a_q[PABITS-1:OFF];
                    fill_way  <= victim;
                    from_pb   <= in_buffer;
                    beat      <= EARLY_RESTART ? a_word : '0;
                    count     <= '0;
                    got       <= '0;
                    // the victim's old line is going: no more hits on it
                    valid[victim][a_q[OFF+IDX-1:OFF]] <= 1'b0;
                    state     <= FILL;
                end

                FILL: if (take) begin
                    got[beat] <= 1'b1;
                    beat      <= beat + 1'b1;
                    count     <= count + 1'b1;
                    if (fill_done) begin
                        valid[fill_way][fill_line[IDX-1:0]]   <= 1'b1;
                        state <= SETTLE;
                    end
                end

                default: state <= LOOKUP; // SETTLE

            endcase

        end

        // what's written at this edge, for a read at the same one
        last_v    <= take;
        last_at   <= beat;
        last_data <= take_data;

    end

    // The buffer: asked for the next line after a miss goes to memory, or
    // once it has served one
    always_ff @(posedge clk) begin

        if (rst || !PREFETCH) begin

            pb_valid <= 1'b0;
            pf_want  <= 1'b0;
            pf_busy  <= 1'b0;

        end

        else begin

            if (prefetch && req_ready) begin
                pf_want <= 1'b0;
                pf_busy <= 1'b1;
                pb_got  <= '0;
                pb_beat <= '0;
            end

            if (pf_busy && resp_valid) begin
                pb_data[pb_beat] <= resp_data;
                pb_got[pb_beat]  <= 1'b1;
                pb_beat          <= pb_beat + 1'b1;
                if (pb_beat == WOFF'(LINE_WORDS - 1)) pf_busy <= 1'b0;
            end

            // a demand fill taken (the bus was free, so no prefetch is on
            // its way), unless the buffer already has the line after it; or
            // the buffer's own line moved into the cache
            if ((demand && req_ready && !(pb_valid && !pf_want && pb_line == after)) ||
                (fill_done && from_pb)) begin
                pb_line  <= after;
                pb_valid <= after_ok;
                pf_want  <= after_ok;
                pb_got   <= '0;
            end

            // fence.i: what it holds, or has asked for, may be old
            if (inv_ack) begin
                pb_valid <= 1'b0;
                pf_want  <= 1'b0;
            end

        end

    end

endmodule // icache
