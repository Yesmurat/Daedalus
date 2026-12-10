/*
Data cache: WAYS-way (1, 2 or 4), LRU; write-back, or write-through with a
WB_DEPTH-entry write buffer (no allocation on a store miss). Arrays are
read from EX and tags compared in MEM; a miss stalls (DMemStall). A store
is kept a cycle (fwd_*), as the next access read the arrays before it.
fence.i (flush) writes every dirty line back - a walk over the sets,
reusing the eviction's states - or drains the write buffer, then has the
instruction cache drop its lines (ic_inval) before it completes.
*/
module dcache #(

    parameter int XLEN       = 32,
    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16,
    parameter bit WRITE_BACK = 1'b1,
    parameter int WB_DEPTH   = 4,    // write-through's buffer
    parameter int WAYS       = 1

) (

    input  logic              clk,
    input  logic              rst,

    // core: the access in EX
    input  logic              read,   // DMemReadE
    input  logic              write,  // DMemWriteE
    input  logic [XLEN-1:0]   addr,   // DMemAddrE
    input  logic [XLEN-1:0]   wdata,  // DMemWDataE: the value in its low bits
    input  logic [XLEN/8-1:0] be, // DMemBEE
    input  logic              flush,  // DMemFenceIE: fence.i
    input  logic              hold,   // the rest of the pipeline is stalled: EX's access waits
    // the answer for the access in MEM
    output logic [XLEN-1:0]   rdata,  // RD_data
    output logic              stall,  // DMemStall

    // memory bus: line reads; line writes (write-back), word writes (write-through)
    output logic              req_valid,
    input  logic              req_ready,
    output logic              req_write,
    output logic              req_line,
    output logic [XLEN-1:0]   req_addr,
    output logic [XLEN-1:0]   req_wdata,
    output logic [XLEN/8-1:0] req_be,
    input  logic              resp_valid,
    input  logic [XLEN-1:0]   resp_data,

    // fence.i: the instruction cache drops its lines, when idle (acknowledged)
    output logic              ic_inval,
    input  logic              ic_inval_ack

);

    localparam int BOFF       = $clog2(XLEN / 8);   // byte-in-word bits
    localparam int LINE_WORDS = LINE_BYTES / (XLEN / 8);
    localparam int SETS       = BYTES / (LINE_BYTES * WAYS);
    localparam int OFF        = $clog2(LINE_BYTES);
    localparam int IDX        = $clog2(SETS);
    localparam int WOFF       = OFF - BOFF;
    localparam int TAGW       = XLEN - OFF - IDX;
    localparam int PW         = WB_DEPTH > 1 ? $clog2(WB_DEPTH) : 1;
    localparam int WW         = WAYS > 1 ? $clog2(WAYS) : 1; // way-number bits

    if (SETS < 2) begin : g_bad
        $error("dcache: BYTES must hold at least two sets of WAYS lines");
    end

    // A store's value, copied to every byte lane its enables could pick
    logic [XLEN-1:0] wrep;

    always_comb begin
        case (be)
            4'b0001, 4'b0010, 4'b0100, 4'b1000: wrep = {(XLEN/8){wdata[7:0]}};
            4'b0011, 4'b1100:                   wrep = {(XLEN/16){wdata[15:0]}};
            default:                            wrep = wdata;
        endcase
    end

    // The arrays, one of each per way
    logic [XLEN-1:0] data_ram [WAYS][SETS*LINE_WORDS];
    logic [TAGW-1:0] tag_ram  [WAYS][SETS];
    logic [SETS-1:0] valid    [WAYS];
    logic [SETS-1:0] dirty    [WAYS];

    typedef enum logic [3:0] { LOOKUP, MISS, FILL, DONE, WBACK, WBURST,
                               FREAD, FSCAN, FDRAIN, FINV } state_t;
    state_t state;

    // The access in MEM and what the arrays held for it (taken when the
    // pipeline moves on: adv)
    logic              m_read, m_write, m_flush;
    logic [XLEN-1:0]   m_addr, m_wdata;
    logic [XLEN/8-1:0] m_be;
    logic [XLEN-1:0]   data_q  [WAYS];
    logic [TAGW-1:0]   tag_q   [WAYS];
    logic [WAYS-1:0]   valid_q, hits;
    logic              hit;
    logic [WW-1:0]     hit_way;
    logic [IDX-1:0]    m_idx;
    logic [WOFF-1:0]   beat;

    // The way a miss replaces: chosen in LOOKUP, kept until the fill is done
    logic [WW-1:0]   victim, way_q, vway;

    // fence.i's walk: the set it's at is m_idx (m_addr's index bits, free
    // while it stalls), and the first dirty way there
    logic            f_found;
    logic [WW-1:0]   f_way;

    always_comb begin
        f_found = 1'b0;
        f_way   = '0;
        for (int w = WAYS - 1; w >= 0; w--)
            if (valid[w][m_idx] && dirty[w][m_idx]) begin
                f_found = 1'b1;
                f_way   = WW'(w);
            end
    end

    assign m_idx = m_addr[OFF+IDX-1:OFF];

    // The data arrays' read: the access in EX, or the dirty line's next word
    logic                rd_en;
    logic [IDX+WOFF-1:0] rd_word;

    logic adv;
    assign adv     = !stall && !hold;
    assign rd_en   = adv || state == WBACK || state == WBURST;
    assign rd_word = state == WBACK  ? {m_idx, {WOFF{1'b0}}}
                   : state == WBURST ? {m_idx, beat + 1'b1}
                   :                   addr[OFF+IDX-1:BOFF];

    always_ff @(posedge clk) begin
        if (rst) begin
            m_read  <= 1'b0;
            m_write <= 1'b0;
            m_flush <= 1'b0;
        end

        else if (adv) begin
            m_read  <= read;
            m_write <= write;
            m_flush <= flush;
        end
        if (adv) begin
            m_addr  <= addr;
            m_wdata <= wrep;
            m_be    <= be;
            for (int w = 0; w < WAYS; w++) begin
                tag_q[w]   <= tag_ram[w][addr[OFF+IDX-1:OFF]];
                valid_q[w] <= valid[w][addr[OFF+IDX-1:OFF]];
            end
        end

        // fence.i's walk: from set 0, a set's tags read before it's scanned
        else if (state == LOOKUP && m_flush)
            m_addr[OFF+IDX-1:OFF] <= '0;
        else if (state == FREAD)
            for (int w = 0; w < WAYS; w++) tag_q[w] <= tag_ram[w][m_idx];
        else if (state == FSCAN && !f_found)
            m_addr[OFF+IDX-1:OFF] <= m_idx + 1'b1;
        if (rd_en)
            for (int w = 0; w < WAYS; w++) data_q[w] <= data_ram[w][rd_word];
    end

    always_comb begin
        hit_way = '0;
        for (int w = 0; w < WAYS; w++) begin
            hits[w] = valid_q[w] && tag_q[w] == m_addr[XLEN-1:OFF+IDX];
            if (hits[w]) hit_way = WW'(w);
        end
    end

    assign hit  = |hits;
    assign vway = state == LOOKUP ? victim : way_q;

    // The write buffer (write-through): a FIFO of word writes
    logic [WB_DEPTH-1:0]  wb_valid;
    logic [XLEN-1-BOFF:0] wb_word [WB_DEPTH];
    logic [XLEN-1:0]      wb_data [WB_DEPTH];
    logic [XLEN/8-1:0]    wb_be   [WB_DEPTH];
    logic [PW-1:0]        wb_head, wb_tail;
    logic                 wb_full, wb_empty, conflict;

    assign wb_full  = &wb_valid;
    assign wb_empty = ~|wb_valid;

    // A fill waits for buffered writes to its line, to read what was written
    always_comb begin
        conflict = 1'b0;
        for (int i = 0; i < WB_DEPTH; i++)
            if (wb_valid[i] && wb_word[i][XLEN-1-BOFF:WOFF] == m_addr[XLEN-1:OFF]) conflict = 1'b1;
    end

    function automatic logic [PW-1:0] wb_next(input logic [PW-1:0] p);
        if (p == PW'(WB_DEPTH - 1)) wb_next = '0;
        else                        wb_next = p + 1'b1;
    endfunction

    // Control
    logic            miss;         // the access in MEM needs its line fetched
    logic            evict;        // 	and the line it replaces is dirty
    logic            push;         // a store into the write buffer, now
    logic            store_now;    // a store into the line, now
    logic            want_fill, fill_ok, accepted;
    logic [XLEN-1:0] ldata;        // the load's word, caught from the fill

    assign miss      = !hit && (m_read || (WRITE_BACK && m_write));
    assign evict     = WRITE_BACK && valid_q[vway] && dirty[vway][m_idx];
    assign push      = !WRITE_BACK && state == LOOKUP && m_write && !wb_full;
    assign store_now = m_write && (state == LOOKUP ? hit && (WRITE_BACK || !wb_full)
                                                   : WRITE_BACK && state == DONE);
    assign want_fill = (state == LOOKUP && miss && !evict) || state == MISS;
    assign fill_ok   = want_fill && !conflict;

    always_comb begin
        req_valid = 1'b0;
        req_write = 1'b0;
        req_line  = 1'b0;
        req_addr  = {wb_word[wb_head], {BOFF{1'b0}}};
        req_wdata = wb_data[wb_head];
        req_be    = wb_be[wb_head];
        if (state == WBACK) begin            // the dirty line, back to memory
            req_valid = !rst;
            req_write = 1'b1;
            req_line  = 1'b1;
            req_addr  = {tag_q[way_q], m_idx, {OFF{1'b0}}};
        end

        else if (state == WBURST) begin  // its words, one per cycle
            req_wdata = data_q[way_q];
        end

        else if (fill_ok) begin          // a line fill
            req_valid = !rst;
            req_addr  = {m_addr[XLEN-1:OFF], {OFF{1'b0}}};
        end

        else if (!wb_empty) begin        // a buffered write
            req_valid = !rst;
            req_write = 1'b1;
        end
    end

    assign accepted = req_valid && req_ready;

    always_comb begin
        case (state)
            LOOKUP:  stall = miss || (!WRITE_BACK && m_write && wb_full) || m_flush;
            DONE:    stall = 1'b0;
            default: stall = 1'b1;
        endcase
    end

    // Stalled on a full write buffer, for a benchmark's counters
    logic full_stall;
    assign full_stall = !WRITE_BACK && state == LOOKUP && m_write && wb_full;

    assign ic_inval = state == FINV;

    // A store's write, kept a cycle for the next access (see the top)
    logic                 fwd_valid;
    logic [XLEN-1-BOFF:0] fwd_word;
    logic [XLEN-1:0]      fwd_data;
    logic [XLEN/8-1:0]    fwd_be;

    always_ff @(posedge clk) begin
        if (rst) fwd_valid <= 1'b0;
        else if (adv) begin
            fwd_valid <= store_now;
            fwd_word  <= m_addr[XLEN-1:BOFF];
            fwd_data  <= m_wdata;
            fwd_be    <= m_be;
        end
    end

    // The hit's word, picked by the hits themselves (one-hot)
    logic [XLEN-1:0] hit_data;

    always_comb begin
        hit_data = '0;
        for (int w = 0; w < WAYS; w++)
            hit_data |= {XLEN{hits[w]}} & data_q[w];
    end

    always_comb begin
        if (state == DONE) rdata = ldata;
        else
            for (int i = 0; i < XLEN / 8; i++)
                rdata[8*i +: 8] = (fwd_valid && fwd_word == m_addr[XLEN-1:BOFF] && fwd_be[i])
                                ? fwd_data[8*i +: 8] : hit_data[8*i +: 8];
    end

    // Replacement: a hit, or the line just filled, becomes the most recent
    logic fill_done, swap;
    assign fill_done = state == FILL && resp_valid && beat == WOFF'(LINE_WORDS - 1);
    assign swap      = state == LOOKUP && (m_read || m_write) && hit;

    cache_lru #(.SETS(SETS), .WAYS(WAYS)) lru (

        .clk       ( clk                          ),
        .rst       ( rst                          ),
        .touch     ( swap || fill_done            ),
        .touch_set ( m_idx                        ),
        .touch_way ( fill_done ? way_q : hit_way  ),
        .victim_set ( m_idx                       ),
        .valid     ( valid_q                      ),
        .victim    ( victim                       )

    );

    // A store writes the way it hit, or the one just filled for it
    logic [WW-1:0] st_way;
    assign st_way = state == LOOKUP ? hit_way : way_q;

    always_ff @(posedge clk) begin

        if (rst) begin

            state    <= LOOKUP;
            for (int w = 0; w < WAYS; w++) valid[w] <= '0;
            for (int w = 0; w < WAYS; w++) dirty[w] <= '0;
            wb_valid <= '0;
            wb_head  <= '0;
            wb_tail  <= '0;

        end

        else begin

            // stores
            if (store_now) begin
                for (int i = 0; i < XLEN / 8; i++)
                    if (m_be[i]) data_ram[st_way][m_addr[OFF+IDX-1:BOFF]][8*i +: 8] <= m_wdata[8*i +: 8];
                if (WRITE_BACK) dirty[st_way][m_idx] <= 1'b1;
            end
            if (push) begin
                wb_valid[wb_tail] <= 1'b1;
                wb_word[wb_tail]  <= m_addr[XLEN-1:BOFF];
                wb_data[wb_tail]  <= m_wdata;
                wb_be[wb_tail]    <= m_be;
                wb_tail           <= wb_next(wb_tail);
            end
            if (accepted && req_write && !req_line) begin
                wb_valid[wb_head] <= 1'b0;
                wb_head           <= wb_next(wb_head);
            end

            // misses
            case (state)

                LOOKUP: if (m_flush) begin
                    state <= WRITE_BACK ? FREAD : FDRAIN;
                end

                else if (miss) begin
                    way_q <= victim;
                    if (evict)                         state <= WBACK;
                    else if (accepted && !req_write) begin
                        beat  <= '0;
                        state <= FILL;
                    end

                    else                               state <= MISS;
                end

                MISS: if (accepted && !req_write) begin
                    beat  <= '0;
                    state <= FILL;
                end

                WBACK: if (accepted) begin
                    beat  <= '0;
                    state <= WBURST;
                end

                WBURST: begin
                    beat <= beat + 1'b1;
                    if (beat == WOFF'(LINE_WORDS - 1)) begin
                        dirty[way_q][m_idx] <= 1'b0;
                        state        <= m_flush ? FSCAN : MISS;
                    end
                end

                FILL: if (resp_valid) begin
                    data_ram[way_q][{m_idx, beat}] <= resp_data;
                    if (beat == m_addr[OFF-1:BOFF]) ldata <= resp_data;
                    beat <= beat + 1'b1;
                    if (fill_done) begin
                        tag_ram[way_q][m_idx] <= m_addr[XLEN-1:OFF+IDX];
                        valid[way_q][m_idx]   <= 1'b1;
                        state          <= DONE;
                    end
                end

                // fence.i: each set's dirty ways written back, then the
                // instruction cache dropped
                FREAD: state <= FSCAN;

                FSCAN: if (f_found) begin
                    way_q <= f_way;
                    state <= WBACK;
                end

                else if (m_idx == IDX'(SETS - 1)) state <= FINV;
                else                              state <= FREAD;

                FDRAIN: if (wb_empty) state <= FINV;

                FINV: if (ic_inval_ack) state <= DONE;

                default: state <= LOOKUP; // DONE

            endcase

        end

    end

endmodule // dcache
