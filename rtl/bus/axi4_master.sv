/*
The caches' memory bus (cache/README.md) as an AXI4 master: line fills and
line write-backs as bursts (reads wrapping, writes INCR), word writes (write-through) as single
beats; 32-bit data, ID 0, one transaction at a time. The bus takes a
request whenever this is idle; its channel's VALID rises in that same
cycle, and the request, registered, holds it until the handshake. A line
write's words, which follow on req_wdata a cycle apart, are buffered for
the W channel. A write ends with its B response, so the next request sees
it. ARPROT[2] marks instruction fills. Error responses aren't acted on
yet (the simulation's checkers flag them; see plan.md, Phase 13).
*/
module axi4_master #(

    parameter int XLEN       = 32,
    parameter int LINE_WORDS = 4

) (

    input  logic              clk,
    input  logic              rst,

    // the caches' bus
    input  logic              req_valid,
    output logic              req_ready,
    input  logic              req_write,
    input  logic              req_line,
    input  logic              req_inst,
    input  logic [XLEN-1:0]   req_addr,
    input  logic [XLEN-1:0]   req_wdata,
    input  logic [XLEN/8-1:0] req_be,
    output logic              resp_valid,
    output logic [XLEN-1:0]   resp_data,

    // AXI4
    output logic              awid,
    output logic [XLEN-1:0]   awaddr,
    output logic [7:0]        awlen,
    output logic [2:0]        awsize,
    output logic [1:0]        awburst,
    output logic              awlock,
    output logic [3:0]        awcache,
    output logic [2:0]        awprot,
    output logic              awvalid,
    input  logic              awready,

    output logic [XLEN-1:0]   wdata,
    output logic [XLEN/8-1:0] wstrb,
    output logic              wlast,
    output logic              wvalid,
    input  logic              wready,

    /* verilator lint_off UNUSEDSIGNAL */
    input  logic              bid,
    input  logic [1:0]        bresp,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic              bvalid,
    output logic              bready,

    output logic              arid,
    output logic [XLEN-1:0]   araddr,
    output logic [7:0]        arlen,
    output logic [2:0]        arsize,
    output logic [1:0]        arburst,
    output logic              arlock,
    output logic [3:0]        arcache,
    output logic [2:0]        arprot,
    output logic              arvalid,
    input  logic              arready,

    /* verilator lint_off UNUSEDSIGNAL */
    input  logic              rid,
    input  logic [1:0]        rresp,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [XLEN-1:0]   rdata,
    input  logic              rlast,
    input  logic              rvalid,
    output logic              rready

);

    localparam int CW = $clog2(LINE_WORDS + 1); // counts 0..LINE_WORDS

    typedef enum logic [1:0] { IDLE, READ, WRITE, RESP } state_t;
    state_t state;

    // The request taken, registered
    logic              q_line, q_inst;
    logic [XLEN-1:0]   q_addr, q_wdata;
    logic [XLEN/8-1:0] q_be;

    logic            take, ar_done, aw_done, w_done;
    logic [CW-1:0]   cap, sent;           // a line write's words: buffered, sent
    logic [XLEN-1:0] line_buf [LINE_WORDS];
    logic            w_avail;

    assign take      = state == IDLE && req_valid && !rst;
    assign req_ready = state == IDLE && !rst;

    // A line write's next word is buffered, or arriving now
    assign w_avail = sent < cap || (sent == cap && cap < CW'(LINE_WORDS));

    // Fixed fields: one-word beats, incrementing bursts, normal accesses
    assign awid    = 1'b0;
    assign arid    = 1'b0;
    assign awsize  = 3'($clog2(XLEN / 8));
    assign arsize  = 3'($clog2(XLEN / 8));
    assign awburst = 2'b01;
    assign arburst = 2'b10; // reads wrap: a fill's first word is the one wanted
    assign awlock  = 1'b0;
    assign arlock  = 1'b0;
    assign awcache = 4'b0011;
    assign arcache = 4'b0011;

    always_comb begin

        // a request's channels go up the cycle it's taken, from the bus...
        if (state == IDLE) begin
            arvalid = take && !req_write;
            awvalid = take && req_write;
            araddr  = req_addr;
            awaddr  = req_addr;
            arlen   = 8'(LINE_WORDS - 1);
            awlen   = req_line ? 8'(LINE_WORDS - 1) : 8'd0;
            arprot  = {req_inst, 2'b01}; // instruction?, secure, privileged
            awprot  = 3'b001;
            wvalid  = take && req_write && !req_line;
            wdata   = req_wdata;
            wstrb   = req_be;
            wlast   = 1'b1;
        end

        // ...and stay up from the registered request until taken
        else begin
            arvalid = state == READ && !ar_done;
            awvalid = state == WRITE && !aw_done;
            araddr  = q_addr;
            awaddr  = q_addr;
            arlen   = 8'(LINE_WORDS - 1);
            awlen   = q_line ? 8'(LINE_WORDS - 1) : 8'd0;
            arprot  = {q_inst, 2'b01};
            awprot  = 3'b001;
            wvalid  = state == WRITE && (q_line ? sent < CW'(LINE_WORDS) && w_avail : !w_done);
            wdata   = !q_line ? q_wdata : sent < cap ? line_buf[sent[$clog2(LINE_WORDS)-1:0]] : req_wdata;
            wstrb   = q_line ? '1 : q_be;
            wlast   = !q_line || sent == CW'(LINE_WORDS - 1);
        end

    end

    assign rready     = state == READ;
    assign bready     = state == RESP;
    assign resp_valid = state == READ && rvalid;
    assign resp_data  = rdata;

    // A write's address and data both handed over (this cycle counts)
    logic aw_all, w_all;
    assign aw_all = aw_done || (awvalid && awready);
    assign w_all  = q_line ? (sent == CW'(LINE_WORDS - 1) && wvalid && wready) || sent == CW'(LINE_WORDS)
                           : w_done || (wvalid && wready);

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

        end

        else begin

            case (state)

                IDLE: if (take) begin
                    q_line  <= req_line;
                    q_inst  <= req_inst;
                    q_addr  <= req_addr;
                    q_wdata <= req_wdata;
                    q_be    <= req_be;
                    cap     <= '0;
                    sent    <= '0;
                    ar_done <= arready;
                    aw_done <= awready;
                    w_done  <= wvalid && wready;
                    if (!req_write)                                  state <= READ;
                    else if (!req_line && awready && wvalid && wready) state <= RESP;
                    else                                             state <= WRITE;
                end

                READ: begin
                    if (arvalid && arready)     ar_done <= 1'b1;
                    if (rvalid && rlast)        state   <= IDLE;
                end

                WRITE: begin
                    if (q_line && cap < CW'(LINE_WORDS)) begin
                        line_buf[cap[$clog2(LINE_WORDS)-1:0]] <= req_wdata;
                        cap <= cap + 1'b1;
                    end
                    if (awvalid && awready)     aw_done <= 1'b1;
                    if (wvalid && wready) begin
                        if (q_line) sent   <= sent + 1'b1;
                        else        w_done <= 1'b1;
                    end
                    if (aw_all && w_all)        state <= RESP;
                end

                default: if (bvalid) state <= IDLE; // RESP

            endcase

        end

    end

endmodule // axi4_master
