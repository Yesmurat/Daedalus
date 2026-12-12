/*
The caches' memory bus (cache/README.md) as an AXI4 master: line fills and
line write-backs as bursts (reads wrapping, writes INCR), word writes (write-through) as single
beats; XLEN-bit data, ID 0, one transaction at a time. The bus takes a
request whenever this is idle and registers it; its channel's VALID rises
the next cycle and holds until the handshake. Every AXI4 output comes from
a flip-flop, so the caches' RAMs and hit logic never reach the pins in the
cycle a request is taken (a cycle per request). A line write's words,
which follow on req_wdata a cycle apart, are buffered, and W sends them
from the buffer. A write ends with its B response, so the next request
sees it. ARPROT[2] marks instruction fills. Error responses aren't acted on
yet (the simulation's checkers flag them; see plan.md, Phase 13).
*/
module axi4_master #(

    parameter int XLEN       = 64,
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

    assign take      = state == IDLE && req_valid && !rst;
    assign req_ready = state == IDLE && !rst;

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

    // The rest from the registered request, up from the cycle after it's taken
    assign arvalid = state == READ && !ar_done;
    assign awvalid = state == WRITE && !aw_done;
    assign araddr  = q_addr;
    assign awaddr  = q_addr;
    assign arlen   = 8'(LINE_WORDS - 1);
    assign awlen   = q_line ? 8'(LINE_WORDS - 1) : 8'd0;
    assign arprot  = {q_inst, 2'b01}; // instruction?, secure, privileged
    assign awprot  = 3'b001;

    // A line write's words once buffered
    assign wvalid = state == WRITE && (q_line ? sent < cap : !w_done);
    assign wdata  = q_line ? line_buf[sent[$clog2(LINE_WORDS)-1:0]] : q_wdata;
    assign wstrb  = q_line ? '1 : q_be;
    assign wlast  = !q_line || sent == CW'(LINE_WORDS - 1);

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
                    ar_done <= 1'b0;
                    aw_done <= 1'b0;
                    w_done  <= 1'b0;
                    state   <= req_write ? WRITE : READ;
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
