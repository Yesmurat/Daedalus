// Data cache: BYTES in lines of LINE_BYTES, WAYS-way set-associative (1,
// 2 or 4; 1 is direct-mapped), least-recently-used replacement
// (cache_lru.sv); write-back (WRITE_BACK, the default) or write-through
// with a WB_DEPTH-entry write buffer.
//
// It sits where the data memory was and keeps its timing: the core gives
// each access from EX (DMemReadE/DMemWriteE, DMemAddrE, ...), every way's
// arrays are read with it, synchronously, and the next cycle - the access
// now in MEM - compares each way's tag. A load that hits returns the word
// from that way; one that misses raises stall (DMemStall, which freezes the
// pipeline), fetches the line from memory into the victim way, and returns
// the word once it's in. The victim is chosen when the miss is seen and
// kept (way_q) until the fill is done. Stores depend on the policy:
//
//   - write-back: a store that hits writes the line and marks it dirty; one
//     that misses fetches the line first, like a load, then writes it. A
//     miss that evicts a dirty line first writes it back to memory, a line
//     write, then fetches the new line.
//   - write-through: a store goes into the write buffer, and into the line
//     too if it's present (no allocation on a store miss); it stalls only if
//     the buffer is full. The buffer drains to memory whenever the bus is
//     free. A line fill goes ahead of buffered writes, unless one of them is
//     to the line being filled: then it waits for the buffer to drain that
//     far, so it reads what the program wrote.
//
// A store writes the line in its MEM cycle, while the next access reads
// the arrays from EX - and a read in the cycle of a write sees the old
// word. So the store is kept for a cycle (fwd_*) and merged into that next
// access's data if it's to the same word. A line fill instead finishes
// before any access is taken (DONE).
//
// The data array has one read port: during a write-back it reads out the
// dirty line, a word a cycle ahead of the bus.
module dcache #(

    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16,
    parameter bit WRITE_BACK = 1'b1,
    parameter int WB_DEPTH   = 4,    // write-through's buffer
    parameter int WAYS       = 1

) (

    input  logic        clk,
    input  logic        rst,

    // core: the access in EX
    input  logic        read,   // DMemReadE
    input  logic        write,  // DMemWriteE
    input  logic [31:0] addr,   // DMemAddrE
    input  logic [31:0] wdata,  // DMemWDataE: the value in its low bits
    input  logic [3:0]  be,     // DMemBEE
    // the answer for the access in MEM
    output logic [31:0] rdata,  // RD_data
    output logic        stall,  // DMemStall

    // memory bus: line reads; line writes (write-back) or word writes
    // (write-through)
    output logic        req_valid,
    input  logic        req_ready,
    output logic        req_write,
    output logic        req_line,
    output logic [31:0] req_addr,
    output logic [31:0] req_wdata,
    output logic [3:0]  req_be,
    input  logic        resp_valid,
    input  logic [31:0] resp_data

);

    localparam int LINE_WORDS = LINE_BYTES / 4;
    localparam int SETS       = BYTES / (LINE_BYTES * WAYS);
    localparam int OFF        = $clog2(LINE_BYTES);
    localparam int IDX        = $clog2(SETS);
    localparam int WOFF       = OFF - 2;
    localparam int TAGW       = 32 - OFF - IDX;
    localparam int PW         = WB_DEPTH > 1 ? $clog2(WB_DEPTH) : 1;
    localparam int WW         = WAYS > 1 ? $clog2(WAYS) : 1; // way-number bits

    if (SETS < 2) begin : g_bad
        $error("dcache: BYTES must hold at least two sets of WAYS lines");
    end

    // A store's value, copied to every byte lane its enables could pick
    // (as dmem.sv does)
    logic [31:0] wrep;

    always_comb begin
        case (be)
            4'b0001, 4'b0010, 4'b0100, 4'b1000: wrep = {4{wdata[7:0]}};
            4'b0011, 4'b1100:                   wrep = {2{wdata[15:0]}};
            default:                            wrep = wdata;
        endcase
    end

    // The arrays, one of each per way
    logic [31:0]     data_ram [WAYS][SETS*LINE_WORDS];
    logic [TAGW-1:0] tag_ram  [WAYS][SETS];
    logic [SETS-1:0] valid    [WAYS];
    logic [SETS-1:0] dirty    [WAYS];

    typedef enum logic [2:0] { LOOKUP, MISS, FILL, DONE, WBACK, WBURST } state_t;
    state_t state;

    // The access in MEM, and what the arrays held for it. Taken from EX
    // only when not stalling.
    logic            m_read, m_write;
    logic [31:0]     m_addr, m_wdata;
    logic [3:0]      m_be;
    logic [31:0]     data_q  [WAYS];
    logic [TAGW-1:0] tag_q   [WAYS];
    logic [WAYS-1:0] valid_q, hits;
    logic            hit;
    logic [WW-1:0]   hit_way;
    logic [IDX-1:0]  m_idx;
    logic [WOFF-1:0] beat;

    // The way a miss replaces: chosen in LOOKUP (victim), kept until the
    // fill is done (way_q)
    logic [WW-1:0]   victim, way_q, vway;

    assign m_idx = m_addr[OFF+IDX-1:OFF];

    // The data arrays' read: the access in EX, or during a write-back the
    // next word of the dirty line (read from every way; way_q's is sent)
    logic                rd_en;
    logic [IDX+WOFF-1:0] rd_word;

    assign rd_en   = !stall || state == WBACK || state == WBURST;
    assign rd_word = state == WBACK  ? {m_idx, {WOFF{1'b0}}}
                   : state == WBURST ? {m_idx, beat + 1'b1}
                   :                   addr[OFF+IDX-1:2];

    always_ff @(posedge clk) begin
        if (rst) begin
            m_read  <= 1'b0;
            m_write <= 1'b0;
        end else if (!stall) begin
            m_read  <= read;
            m_write <= write;
        end
        if (!stall) begin
            m_addr  <= addr;
            m_wdata <= wrep;
            m_be    <= be;
            for (int w = 0; w < WAYS; w++) begin
                tag_q[w]   <= tag_ram[w][addr[OFF+IDX-1:OFF]];
                valid_q[w] <= valid[w][addr[OFF+IDX-1:OFF]];
            end
        end
        if (rd_en)
            for (int w = 0; w < WAYS; w++) data_q[w] <= data_ram[w][rd_word];
    end

    always_comb begin
        hit_way = '0;
        for (int w = 0; w < WAYS; w++) begin
            hits[w] = valid_q[w] && tag_q[w] == m_addr[31:OFF+IDX];
            if (hits[w]) hit_way = WW'(w);
        end
    end

    assign hit  = |hits;
    assign vway = state == LOOKUP ? victim : way_q;

    // The write buffer (write-through): a FIFO of word writes
    logic [WB_DEPTH-1:0] wb_valid;
    logic [29:0]         wb_word [WB_DEPTH];
    logic [31:0]         wb_data [WB_DEPTH];
    logic [3:0]          wb_be   [WB_DEPTH];
    logic [PW-1:0]       wb_head, wb_tail;
    logic                wb_full, wb_empty, conflict;

    assign wb_full  = &wb_valid;
    assign wb_empty = ~|wb_valid;

    always_comb begin
        conflict = 1'b0;
        for (int i = 0; i < WB_DEPTH; i++)
            if (wb_valid[i] && wb_word[i][29:WOFF] == m_addr[31:OFF]) conflict = 1'b1;
    end

    function automatic logic [PW-1:0] wb_next(input logic [PW-1:0] p);
        return (p == PW'(WB_DEPTH - 1)) ? '0 : p + 1'b1;
    endfunction

    // Control
    logic        miss;         // the access in MEM needs its line fetched
    logic        evict;        //   and the line it replaces is dirty
    logic        push;         // a store into the write buffer, now
    logic        store_now;    // a store into the line, now
    logic        want_fill, fill_ok, accepted;
    logic [31:0] ldata;        // the load's word, caught from the fill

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
        req_addr  = {wb_word[wb_head], 2'b00};
        req_wdata = wb_data[wb_head];
        req_be    = wb_be[wb_head];
        if (state == WBACK) begin            // the dirty line, back to memory
            req_valid = !rst;
            req_write = 1'b1;
            req_line  = 1'b1;
            req_addr  = {tag_q[way_q], m_idx, {OFF{1'b0}}};
        end else if (state == WBURST) begin  // its words, one per cycle
            req_wdata = data_q[way_q];
        end else if (fill_ok) begin          // a line fill
            req_valid = !rst;
            req_addr  = {m_addr[31:OFF], {OFF{1'b0}}};
        end else if (!wb_empty) begin        // a buffered write
            req_valid = !rst;
            req_write = 1'b1;
        end
    end

    assign accepted = req_valid && req_ready;

    always_comb begin
        case (state)
            LOOKUP:  stall = miss || (!WRITE_BACK && m_write && wb_full);
            DONE:    stall = 1'b0;
            default: stall = 1'b1;
        endcase
    end

    // Stalled on a full write buffer, for a benchmark's counters
    logic full_stall;
    assign full_stall = !WRITE_BACK && state == LOOKUP && m_write && wb_full;

    // A store's write, kept a cycle for the next access (see the top)
    logic        fwd_valid;
    logic [29:0] fwd_word;
    logic [31:0] fwd_data;
    logic [3:0]  fwd_be;

    always_ff @(posedge clk) begin
        if (rst) fwd_valid <= 1'b0;
        else if (!stall) begin
            fwd_valid <= store_now;
            fwd_word  <= m_addr[31:2];
            fwd_data  <= m_wdata;
            fwd_be    <= m_be;
        end
    end

    always_comb begin
        if (state == DONE) rdata = ldata;
        else
            for (int i = 0; i < 4; i++)
                rdata[8*i +: 8] = (fwd_valid && fwd_word == m_addr[31:2] && fwd_be[i])
                                ? fwd_data[8*i +: 8] : data_q[hit_way][8*i +: 8];
    end

    // Replacement: a load or store that hits, or the line just filled,
    // becomes the most recent
    logic fill_done, swap;
    assign fill_done = state == FILL && resp_valid && beat == WOFF'(LINE_WORDS - 1);
    assign swap      = state == LOOKUP && (m_read || m_write) && hit;

    cache_lru #(.SETS(SETS), .WAYS(WAYS)) lru (

        .clk       ( clk                          ),
        .rst       ( rst                          ),
        .touch     ( swap || fill_done            ),
        .touch_set ( m_idx                        ),
        .touch_way ( fill_done ? way_q : hit_way  ),
        .set       ( m_idx                        ),
        .valid     ( valid_q                      ),
        .victim    ( victim                       )

    );

    // The way a store writes: the one it hit, or the one just filled for it
    logic [WW-1:0] st_way;
    assign st_way = state == LOOKUP ? hit_way : way_q;

    always_ff @(posedge clk) begin

        if (rst) begin

            state    <= LOOKUP;
            valid    <= '{default: '0};
            dirty    <= '{default: '0};
            wb_valid <= '0;
            wb_head  <= '0;
            wb_tail  <= '0;

        end else begin

            // stores
            if (store_now) begin
                for (int i = 0; i < 4; i++)
                    if (m_be[i]) data_ram[st_way][m_addr[OFF+IDX-1:2]][8*i +: 8] <= m_wdata[8*i +: 8];
                if (WRITE_BACK) dirty[st_way][m_idx] <= 1'b1;
            end
            if (push) begin
                wb_valid[wb_tail] <= 1'b1;
                wb_word[wb_tail]  <= m_addr[31:2];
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

                LOOKUP: if (miss) begin
                    way_q <= victim;
                    if (evict)                         state <= WBACK;
                    else if (accepted && !req_write) begin
                        beat  <= '0;
                        state <= FILL;
                    end else                           state <= MISS;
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
                        state        <= MISS;
                    end
                end

                FILL: if (resp_valid) begin
                    data_ram[way_q][{m_idx, beat}] <= resp_data;
                    if (beat == m_addr[OFF-1:2]) ldata <= resp_data;
                    beat <= beat + 1'b1;
                    if (fill_done) begin
                        tag_ram[way_q][m_idx] <= m_addr[31:OFF+IDX];
                        valid[way_q][m_idx]   <= 1'b1;
                        state          <= DONE;
                    end
                end

                default: state <= LOOKUP; // DONE

            endcase

        end

    end

endmodule // dcache
