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
// Instructions and data are kept in separate arrays, as in the single-cycle-
// memory systems: the test programs are linked for separate instruction and data
// memories (tests/env/link.ld), each decoding only its low address bits.
// req_inst picks the array; only the data array is written. Contents are
// loaded like imem.sv and dmem.sv: from IINIT/DINIT, or the +IMEM/+DMEM
// plusargs.
module mainmem #(

    parameter int IDEPTH     = 8192, // words
    parameter int DDEPTH     = 4096,
    parameter int LINE_WORDS = 4,
    parameter int LATENCY    = 10,   // cycles to the first word (>= 1)
    parameter     IINIT      = "",
    parameter     DINIT      = ""

) (

    input  logic        clk,
    input  logic        rst,

    input  logic        req_valid,
    output logic        req_ready,
    input  logic        req_write,
    input  logic        req_line,   // a write of a whole line
    input  logic        req_inst,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [3:0]  req_be,

    output logic        resp_valid,
    output logic [31:0] resp_data

);

    localparam int IAW = $clog2(IDEPTH);
    localparam int DAW = $clog2(DDEPTH);

    logic [31:0] IMEM[IDEPTH];
    logic [31:0] DMEM[DDEPTH];

    int latency      = LATENCY;
    int write_cycles = -1; // the latency, unless set
    int jitter       = 0;

    initial begin
        string ifile, dfile;
        ifile = "imem.hex";
        dfile = "dmem.hex";
        void'($value$plusargs("IMEM=%s", ifile));
        void'($value$plusargs("DMEM=%s", dfile));
        if (IINIT != "") ifile = IINIT;
        if (DINIT != "") dfile = DINIT;
        $readmemh(ifile, IMEM);
        $readmemh(dfile, DMEM);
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
    logic        inst, write;
    int          beat;

    assign req_ready  = state == IDLE && !rst;
    assign resp_valid = state == BURST;
    assign resp_data  = inst ? IMEM[IAW'(word + 30'(beat))] : DMEM[DAW'(word + 30'(beat))];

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
                    inst  <= req_inst;
                    write <= req_write;
                    beat  <= 0;
                    count <= wait_cycles;
                    if (req_write && !req_line)
                        for (int i = 0; i < 4; i++)
                            if (req_be[i]) DMEM[DAW'(req_addr[31:2])][8*i +: 8] <= req_wdata[8*i +: 8];
                    if (req_write && req_line) state <= WBURST;
                    else if (wait_cycles > 0)  state <= WAIT;
                    else if (!req_write)       state <= BURST;
                end

                // a line write's words, then the rest of its time
                WBURST: begin
                    DMEM[DAW'(word + 30'(beat))] <= req_wdata;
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
