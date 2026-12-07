// Instruction cache: BYTES in lines of LINE_BYTES, WAYS-way set-associative
// (1, 2 or 4; 1 is direct-mapped), least-recently-used replacement
// (cache_lru.sv).
//
// It sits where the instruction memory was and keeps its timing: the core
// gives the next fetch address (IMemAddr) a cycle ahead, and every way's
// data, tag and valid arrays are read with it, synchronously, so they can
// be SRAM. The next cycle compares each way's tag against that address, now
// the core's PCF: a hit selects that way's instruction, a miss raises stall
// (IMemStall) and fetches the line from memory into the victim way.
//
// While it stalls, the core keeps giving the same address - or a new one,
// when a mispredict redirects fetch; a line fill already started still
// completes, and the next lookup is then for the new address.
//
// The arrays are written by a fill while they're read; a read in the cycle
// of a write sees the old contents, so a fill is followed by one cycle in
// which nothing is decided (SETTLE) before the address is looked up again.
module icache #(

    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16,
    parameter int WAYS       = 1

) (

    input  logic        clk,
    input  logic        rst,

    // core
    input  logic [31:0] addr,   // IMemAddr
    output logic [31:0] rdata,  // RD_instr
    output logic        stall,  // IMemStall

    // memory bus: line reads
    output logic        req_valid,
    input  logic        req_ready,
    output logic [31:0] req_addr,
    input  logic        resp_valid,
    input  logic [31:0] resp_data

);

    localparam int LINE_WORDS = LINE_BYTES / 4;
    localparam int SETS       = BYTES / (LINE_BYTES * WAYS);
    localparam int OFF        = $clog2(LINE_BYTES); // byte-offset bits
    localparam int IDX        = $clog2(SETS);       // index bits
    localparam int WOFF       = OFF - 2;            // word-offset bits
    localparam int TAGW       = 32 - OFF - IDX;
    localparam int WW         = WAYS > 1 ? $clog2(WAYS) : 1; // way-number bits

    if (SETS < 2) begin : g_bad
        $error("icache: BYTES must hold at least two sets of WAYS lines");
    end

    // The arrays, one of each per way
    logic [31:0]     data_ram [WAYS][SETS*LINE_WORDS];
    logic [TAGW-1:0] tag_ram  [WAYS][SETS];
    logic [SETS-1:0] valid    [WAYS];

    // Lookup: every way read at the address the core gives, compared the
    // next cycle
    logic [31:0]     a_q;
    logic [31:0]     data_q  [WAYS];
    logic [TAGW-1:0] tag_q   [WAYS];
    logic [WAYS-1:0] valid_q, hits;
    logic            hit;
    logic [WW-1:0]   hit_way;

    always_ff @(posedge clk) begin
        a_q <= addr;
        for (int w = 0; w < WAYS; w++) begin
            data_q[w]  <= data_ram[w][addr[OFF+IDX-1:2]];
            tag_q[w]   <= tag_ram[w][addr[OFF+IDX-1:OFF]];
            valid_q[w] <= valid[w][addr[OFF+IDX-1:OFF]];
        end
    end

    always_comb begin
        hit_way = '0;
        for (int w = 0; w < WAYS; w++) begin
            hits[w] = valid_q[w] && tag_q[w] == a_q[31:OFF+IDX];
            if (hits[w]) hit_way = WW'(w);
        end
    end

    assign hit   = |hits;
    assign rdata = data_q[hit_way];

    // Line fills
    typedef enum logic [1:0] { LOOKUP, FILL, SETTLE } state_t;
    state_t state;

    logic [31-OFF:0] fill_line; // line address being filled
    logic [WW-1:0]   fill_way;  //   and the way it goes into
    logic [WOFF-1:0] beat;
    logic            fill_done;
    logic [WW-1:0]   victim;

    assign stall     = state != LOOKUP || !hit;
    assign req_valid = state == LOOKUP && !hit && !rst;
    assign req_addr  = {a_q[31:OFF], {OFF{1'b0}}};
    assign fill_done = state == FILL && resp_valid && beat == WOFF'(LINE_WORDS - 1);

    // Replacement: a hit, or the line just filled, becomes the most recent
    cache_lru #(.SETS(SETS), .WAYS(WAYS)) lru (

        .clk       ( clk                                       ),
        .rst       ( rst                                       ),
        .touch     ( (state == LOOKUP && hit) || fill_done     ),
        .touch_set ( fill_done ? fill_line[IDX-1:0] : a_q[OFF+IDX-1:OFF] ),
        .touch_way ( fill_done ? fill_way : hit_way            ),
        .set       ( a_q[OFF+IDX-1:OFF]                        ),
        .valid     ( valid_q                                   ),
        .victim    ( victim                                    )

    );

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= LOOKUP;
            valid <= '{default: '0};

        end else begin

            case (state)

                LOOKUP: if (req_valid && req_ready) begin
                    fill_line <= a_q[31:OFF];
                    fill_way  <= victim;
                    beat      <= '0;
                    state     <= FILL;
                end

                FILL: if (resp_valid) begin
                    data_ram[fill_way][{fill_line[IDX-1:0], beat}] <= resp_data;
                    beat <= beat + 1'b1;
                    if (fill_done) begin
                        tag_ram[fill_way][fill_line[IDX-1:0]] <= fill_line[31-OFF:IDX];
                        valid[fill_way][fill_line[IDX-1:0]]   <= 1'b1;
                        state <= SETTLE;
                    end
                end

                default: state <= LOOKUP; // SETTLE

            endcase

        end

    end

endmodule // icache
