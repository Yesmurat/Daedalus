// Main memory behind the caches: a latency model, for simulation only.
//
// One request at a time over the memory bus (see rtl/cache/README.md):
//
//   - a read returns a line: LINE_WORDS words, the first `latency` cycles
//     after the request is accepted, then one per cycle (a burst);
//   - a word write stores one word (byte enables apply) and keeps the
//     memory busy for `write_cycles` cycles;
//   - a line write (req_line) takes the line's words in the LINE_WORDS
//     cycles after the request, one per cycle, and keeps the memory busy
//     as long as a read would be: `write_cycles` + LINE_WORDS cycles in
//     all.
//
// `latency` is LATENCY unless overridden at run time with +MEMLAT=<cycles>,
// and `write_cycles` is the latency unless set with +MEMWRITE=<cycles>;
// +MEMJITTER=<cycles> adds a random 0..<cycles> to each request (per
// +verilator+seed), to vary the caches' timing.
//
// One array for instructions and data, one address map from RAM's base
// (0x8000_0000), decoding only the low address bits: a store is seen by
// later reads of either kind (req_inst is only the request's kind). Loaded
// like rtl/memory/ram.sv: from INIT, or the +MEM plusarg.
module mainmem #(

    parameter int DEPTH      = 32768, // words
    parameter int LINE_WORDS = 4,
    parameter int LATENCY    = 10,    // cycles to the first word (>= 1)
    parameter     INIT       = ""

) (

    input  logic        clk,
    input  logic        rst,

    input  logic        req_valid,
    output logic        req_ready,
    input  logic        req_write,
    input  logic        req_line,   // a write of a whole line
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic        req_inst,   // the kind of request only: the bus carries it
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [3:0]  req_be,

    output logic        resp_valid,
    output logic [31:0] resp_data

);

    localparam int AW = $clog2(DEPTH);

    logic [31:0] MEM[DEPTH];

    int latency      = LATENCY;
    int write_cycles = -1; // the latency, unless set
    int jitter       = 0;

    initial begin
        string file;
        file = "mem.hex";
        void'($value$plusargs("MEM=%s", file));
        if (INIT != "") file = INIT;
        $readmemh(file, MEM);
        void'($value$plusargs("MEMLAT=%d", latency));
        void'($value$plusargs("MEMWRITE=%d", write_cycles));
        void'($value$plusargs("MEMJITTER=%d", jitter));
        if (latency < 1) latency = 1;
        if (write_cycles < 1) write_cycles = latency;
    end

    typedef enum logic [1:0] { IDLE, WAIT, BURST, WBURST } state_t;
    state_t state;

    int          count; // WAIT cycles left, this one included
    logic [29:0] word;  // the request's word address
    logic        write;
    int          beat;

    assign req_ready  = state == IDLE && !rst;
    assign resp_valid = state == BURST;
    assign resp_data  = MEM[AW'(word + 30'(beat))];

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

        end else begin

            case (state)

                IDLE: if (req_valid) begin
                    int wait_cycles;
                    wait_cycles = (req_write ? write_cycles : latency) - 1
                                + (jitter > 0 ? int'($urandom % (jitter + 1)) : 0);
                    word  <= req_addr[31:2];
                    write <= req_write;
                    beat  <= 0;
                    count <= wait_cycles;
                    if (req_write && !req_line)
                        for (int i = 0; i < 4; i++)
                            if (req_be[i]) MEM[AW'(req_addr[31:2])][8*i +: 8] <= req_wdata[8*i +: 8];
                    if (req_write && req_line) state <= WBURST;
                    else if (wait_cycles > 0)  state <= WAIT;
                    else if (!req_write)       state <= BURST;
                end

                // a line write's words, then the rest of its time
                WBURST: begin
                    MEM[AW'(word + 30'(beat))] <= req_wdata;
                    beat <= beat + 1;
                    if (beat == LINE_WORDS - 1) state <= count > 0 ? WAIT : IDLE;
                end

                WAIT: if (count <= 1) state <= write ? IDLE : BURST;
                      else            count <= count - 1;

                BURST: begin
                    beat <= beat + 1;
                    if (beat == LINE_WORDS - 1) state <= IDLE;
                end

                default: state <= IDLE;

            endcase

        end

    end

endmodule // mainmem
