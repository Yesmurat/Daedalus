// Main memory as an AXI4 slave: a latency model, for simulation only.
//
// One array for instructions and data, one address map from RAM's base
// (0x8000_0000), decoding only the low address bits; one transaction at a
// time, incrementing bursts of XLEN-bit beats (the array is of 32-bit
// words, as the images are):
//
//   - a read's first beat comes `latency` cycles after its address is
//     taken, then one a cycle;
//   - a write's data is taken a beat a cycle; its response comes
//     `write_cycles` - 1 cycles after the last beat (at least 1), so the
//     master is free when the memory is.
//
// `latency` is LATENCY unless overridden at run time with +MEMLAT=<cycles>,
// and `write_cycles` is the latency unless set with +MEMWRITE=<cycles>;
// +MEMJITTER=<cycles> adds a random 0..<cycles> to each (per
// +verilator+seed), to vary the caches' timing - and then also holds its
// READYs low in a quarter of the cycles, and pauses between read beats, so
// the master must hold its VALIDs and data steady (AXI4 lets a slave do
// both). Loaded like
// rtl/memory/ram.sv: from INIT, or the +MEM plusarg.
module axi_mem #(

    parameter int XLEN    = 64,
    parameter int DEPTH   = 32768, // 32-bit words
    parameter int LATENCY = 10,    // cycles to the first word (>= 1)
    parameter     INIT    = ""

) (

    input  logic              clk,
    input  logic              rst,

    input  logic              awid,
    input  logic [XLEN-1:0]   awaddr,
    input  logic [7:0]        awlen,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [2:0]        awsize, // words, incrementing: the checkers see to it
    input  logic [1:0]        awburst,
    input  logic              awlock,
    input  logic [3:0]        awcache,
    input  logic [2:0]        awprot,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic              awvalid,
    output logic              awready,

    input  logic [XLEN-1:0]   wdata,
    input  logic [XLEN/8-1:0] wstrb,
    input  logic              wlast,
    input  logic              wvalid,
    output logic              wready,

    output logic              bid,
    output logic [1:0]        bresp,
    output logic              bvalid,
    input  logic              bready,

    input  logic              arid,
    input  logic [XLEN-1:0]   araddr,
    input  logic [7:0]        arlen,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [2:0]        arsize,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [1:0]        arburst, // INCR, or WRAP
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic              arlock,
    input  logic [3:0]        arcache,
    input  logic [2:0]        arprot,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic              arvalid,
    output logic              arready,

    output logic              rid,
    output logic [XLEN-1:0]   rdata,
    output logic [1:0]        rresp,
    output logic              rlast,
    output logic              rvalid,
    input  logic              rready

);

    localparam int AW = $clog2(DEPTH);
    localparam int WB = XLEN / 32; // words a beat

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

    function automatic int jit();
        jit = jitter > 0 ? int'($urandom % (jitter + 1)) : 0;
    endfunction

    typedef enum logic [2:0] { IDLE, RWAIT, RBURST, RGAP, WDATA, BWAIT, BRESP } state_t;
    state_t state;

    // With jitter: busy now and then (READYs low), and a pause after a beat
    logic busy, pause;

    always_ff @(posedge clk) begin

        busy  <= jitter > 0 && ($urandom % 4) == 0;
        pause <= jitter > 0 && ($urandom % 4) == 0;

    end

    int          count;            // waiting cycles left, this one included
    logic [29:0] word;             // the burst's first word
    logic [29:0] at;               // this beat's first word
    logic [29:0] wrap;             // a wrapping read's offset bits, else 0
    logic [29:0] aw_word, ar_word; // an address's, aligned to a beat
    logic [7:0]  len, beat;
    logic        id;

    // A read first; a write's first beat may come with its address
    assign arready = state == IDLE && !rst && !busy;
    assign awready = state == IDLE && !rst && !busy && !arvalid;
    assign wready  = ((state == IDLE && !arvalid && awvalid) || state == WDATA) && !rst && !busy;

    assign rvalid  = state == RBURST;
    assign at      = (wrap == 30'b0) ? word + 30'(beat) * 30'(WB)
                   : (word & ~wrap) | ((word + 30'(beat) * 30'(WB)) & wrap);
    assign aw_word = awaddr[31:2] & ~30'(WB - 1);
    assign ar_word = araddr[31:2] & ~30'(WB - 1);

    always_comb
        for (int w = 0; w < WB; w++)
            rdata[32*w +: 32] = MEM[AW'(at + 30'(w))];
    assign rlast = beat == len;
    assign rresp = 2'b00;
    assign rid   = id;

    assign bvalid = state == BRESP;
    assign bresp  = 2'b00;
    assign bid    = id;

    // The cycles from a write's last beat to its response: free when the
    // memory is, after write_cycles in all
    function automatic int bdelay();
        bdelay = (write_cycles > 1 ? write_cycles - 1 : 1) + jit();
    endfunction

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

        end

        else begin

            case (state)

                IDLE: if (busy) begin
                    // nothing taken
                end

                else if (arvalid) begin
                    int d;
                    d = latency + jit();
                    word  <= ar_word;
                    wrap  <= arburst == 2'b10 ? 30'(arlen) * 30'(WB) + 30'(WB - 1) : 30'b0;
                    len   <= arlen;
                    id    <= arid;
                    beat  <= '0;
                    count <= d - 1;
                    state <= d == 1 ? RBURST : RWAIT;
                end

                else if (awvalid) begin
                    int d;
                    d = bdelay();
                    word  <= aw_word;
                    wrap  <= 30'b0;
                    len   <= awlen;
                    id    <= awid;
                    beat  <= '0;
                    state <= WDATA;
                    if (wvalid) begin
                        for (int i = 0; i < XLEN / 8; i++)
                            if (wstrb[i]) MEM[AW'(aw_word + 30'(i / 4))][8*(i % 4) +: 8] <= wdata[8*i +: 8];
                        beat <= 8'd1;
                        if (wlast) begin
                            count <= d - 1;
                            state <= d == 1 ? BRESP : BWAIT;
                        end
                    end
                end

                RWAIT: if (count <= 1) state <= RBURST;
                       else count <= count - 1;

                RBURST: if (rready) begin
                    beat <= beat + 1'b1;
                    if (rlast)      state <= IDLE;
                    else if (pause) state <= RGAP;
                end

                RGAP: state <= RBURST;

                WDATA: if (wvalid && !busy) begin
                    int d;
                    d = bdelay();
                    for (int i = 0; i < XLEN / 8; i++)
                        if (wstrb[i]) MEM[AW'(at + 30'(i / 4))][8*(i % 4) +: 8] <= wdata[8*i +: 8];
                    beat <= beat + 1'b1;
                    if (wlast) begin
                        count <= d - 1;
                        state <= d == 1 ? BRESP : BWAIT;
                    end
                end

                BWAIT: if (count <= 1) state <= BRESP;
                       else count <= count - 1;

                default: if (bready) state <= IDLE; // BRESP

            endcase

        end

    end

endmodule // axi_mem
