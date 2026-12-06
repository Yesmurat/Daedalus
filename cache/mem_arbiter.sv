// Shares the memory bus between the instruction and data caches (see
// cache/README.md for the bus).
//
// Priority: the data cache's line fills and line writes (a dirty line
// written back before a fill), then instruction-cache fills, then the data
// cache's buffered word writes. A data miss stalls the whole pipeline, an
// instruction fill only fetch, and a buffered write nothing until the
// buffer fills up. The core is in order, so nobody starves: an instruction
// fill waiting on writes stops new stores from being fetched.
//
// The memory takes one request at a time; a read's response beats go back
// to whichever cache asked for it.
module mem_arbiter (

    input  logic        clk,
    input  logic        rst,

    // instruction cache: reads only
    input  logic        i_req_valid,
    output logic        i_req_ready,
    input  logic [31:0] i_req_addr,
    output logic        i_resp_valid,

    // data cache: reads and writes
    input  logic        d_req_valid,
    output logic        d_req_ready,
    input  logic        d_req_write,
    input  logic        d_req_line,
    input  logic [31:0] d_req_addr,
    input  logic [31:0] d_req_wdata,
    input  logic [3:0]  d_req_be,
    output logic        d_resp_valid,

    // memory
    output logic        m_req_valid,
    input  logic        m_req_ready,
    output logic        m_req_write,
    output logic        m_req_line,
    output logic        m_req_inst,
    output logic [31:0] m_req_addr,
    output logic [31:0] m_req_wdata,
    output logic [3:0]  m_req_be,
    input  logic        m_resp_valid

);

    logic pick_d;  // this cycle's request is the data cache's
    logic owner_d; // the read in progress is the data cache's

    assign pick_d = d_req_valid && (!d_req_write || d_req_line || !i_req_valid);

    assign m_req_valid = d_req_valid | i_req_valid;
    assign m_req_write = pick_d & d_req_write;
    assign m_req_line  = pick_d & d_req_line;
    assign m_req_inst  = ~pick_d;
    assign m_req_addr  = pick_d ? d_req_addr : i_req_addr;
    assign m_req_wdata = d_req_wdata; // also a line write's words, after it's taken
    assign m_req_be    = d_req_be;

    assign d_req_ready = m_req_ready &  pick_d;
    assign i_req_ready = m_req_ready & ~pick_d;

    always_ff @(posedge clk)
        if (rst)                              owner_d <= 1'b0;
        else if (m_req_valid && m_req_ready) owner_d <= pick_d;

    assign d_resp_valid = m_resp_valid &  owner_d;
    assign i_resp_valid = m_resp_valid & ~owner_d;

endmodule // mem_arbiter
