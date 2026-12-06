// Data cache: direct-mapped, BYTES in lines of LINE_BYTES, write-through
// with a WB_DEPTH-entry write buffer.
//
// It sits where the data memory was and keeps its timing: the core gives
// each access from EX (DMemReadE/DMemWriteE, DMemAddrE, ...), the arrays
// are read with it, synchronously, and the next cycle - the access now in
// MEM - compares the tag:
//
//   - a load that hits returns the word; one that misses raises stall
//     (DMemStall, which freezes the pipeline), fetches the line from
//     memory, and returns the word once it's in;
//   - a store goes into the write buffer, and into the line too if it's
//     present (no allocation on a store miss). It stalls only if the
//     buffer is full.
//
// The buffer drains to memory whenever the bus is free. A line fill goes
// ahead of buffered writes, unless one of them is to the line being filled:
// then it waits for the buffer to drain that far, so it reads what the
// program wrote.
//
// A store that hits writes the line in its MEM cycle, while the next access
// reads the arrays from EX - and a read in the cycle of a write sees the
// old word. So the store is kept for a cycle (fwd_*) and merged into that
// next access's data if it's to the same word. A line fill instead
// finishes before any access is taken (DONE).
module dcache #(

    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16,
    parameter int WB_DEPTH   = 4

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

    // memory bus: line reads, word writes
    output logic        req_valid,
    input  logic        req_ready,
    output logic        req_write,
    output logic [31:0] req_addr,
    output logic [31:0] req_wdata,
    output logic [3:0]  req_be,
    input  logic        resp_valid,
    input  logic [31:0] resp_data

);

    localparam int LINE_WORDS = LINE_BYTES / 4;
    localparam int SETS       = BYTES / LINE_BYTES;
    localparam int OFF        = $clog2(LINE_BYTES);
    localparam int IDX        = $clog2(SETS);
    localparam int WOFF       = OFF - 2;
    localparam int TAGW       = 32 - OFF - IDX;
    localparam int PW         = WB_DEPTH > 1 ? $clog2(WB_DEPTH) : 1;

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

    // The arrays
    logic [31:0]     data_ram [SETS*LINE_WORDS];
    logic [TAGW-1:0] tag_ram  [SETS];
    logic [SETS-1:0] valid;

    // The access in MEM, and what the arrays held for it. Taken from EX
    // only when not stalling.
    logic            m_read, m_write;
    logic [31:0]     m_addr, m_wdata;
    logic [3:0]      m_be;
    logic [31:0]     data_q;
    logic [TAGW-1:0] tag_q;
    logic            valid_q, hit;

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
            data_q  <= data_ram[addr[OFF+IDX-1:2]];
            tag_q   <= tag_ram[addr[OFF+IDX-1:OFF]];
            valid_q <= valid[addr[OFF+IDX-1:OFF]];
        end
    end

    assign hit = valid_q && tag_q == m_addr[31:OFF+IDX];

    // The write buffer: a FIFO of word writes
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
    typedef enum logic [1:0] { LOOKUP, MISS, FILL, DONE } state_t;
    state_t state;

    logic            store_ok, want_fill, fill_ok, accepted;
    logic [WOFF-1:0] beat;
    logic [31:0]     ldata; // the load's word, caught from the fill

    assign store_ok  = state == LOOKUP && m_write && !wb_full;
    assign want_fill = (state == LOOKUP && m_read && !hit) || state == MISS;
    assign fill_ok   = want_fill && !conflict;

    assign req_valid = !rst && (fill_ok || !wb_empty);
    assign req_write = !fill_ok;
    assign req_addr  = fill_ok ? {m_addr[31:OFF], {OFF{1'b0}}} : {wb_word[wb_head], 2'b00};
    assign req_wdata = wb_data[wb_head];
    assign req_be    = wb_be[wb_head];
    assign accepted  = req_valid && req_ready;

    // Stalled on a full write buffer, for a benchmark's counters
    logic full_stall;
    assign full_stall = state == LOOKUP && m_write && wb_full;

    always_comb begin
        case (state)
            LOOKUP:  stall = (m_read && !hit) || (m_write && wb_full);
            DONE:    stall = 1'b0;
            default: stall = 1'b1; // MISS, FILL
        endcase
    end

    // A store hit's write, kept a cycle for the next access (see the top)
    logic        fwd_valid;
    logic [29:0] fwd_word;
    logic [31:0] fwd_data;
    logic [3:0]  fwd_be;

    always_ff @(posedge clk) begin
        if (rst) fwd_valid <= 1'b0;
        else if (!stall) begin
            fwd_valid <= store_ok && hit;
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
                                ? fwd_data[8*i +: 8] : data_q[8*i +: 8];
    end

    always_ff @(posedge clk) begin

        if (rst) begin

            state    <= LOOKUP;
            valid    <= '0;
            wb_valid <= '0;
            wb_head  <= '0;
            wb_tail  <= '0;

        end else begin

            // the buffer
            if (store_ok) begin
                wb_valid[wb_tail] <= 1'b1;
                wb_word[wb_tail]  <= m_addr[31:2];
                wb_data[wb_tail]  <= m_wdata;
                wb_be[wb_tail]    <= m_be;
                wb_tail           <= wb_next(wb_tail);
                if (hit)
                    for (int i = 0; i < 4; i++)
                        if (m_be[i]) data_ram[m_addr[OFF+IDX-1:2]][8*i +: 8] <= m_wdata[8*i +: 8];
            end
            if (accepted && req_write) begin
                wb_valid[wb_head] <= 1'b0;
                wb_head           <= wb_next(wb_head);
            end

            // line fills
            case (state)

                LOOKUP, MISS: if (want_fill) begin
                    if (accepted && !req_write) begin
                        beat  <= '0;
                        state <= FILL;
                    end else
                        state <= MISS;
                end

                FILL: if (resp_valid) begin
                    data_ram[{m_addr[OFF+IDX-1:OFF], beat}] <= resp_data;
                    if (beat == m_addr[OFF-1:2]) ldata <= resp_data;
                    beat <= beat + 1'b1;
                    if (beat == WOFF'(LINE_WORDS - 1)) begin
                        tag_ram[m_addr[OFF+IDX-1:OFF]] <= m_addr[31:OFF+IDX];
                        valid[m_addr[OFF+IDX-1:OFF]]   <= 1'b1;
                        state <= DONE;
                    end
                end

                default: state <= LOOKUP; // DONE

            endcase

        end

    end

endmodule // dcache
