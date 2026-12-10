/*
The core's uncached I/O (0x4xxx_xxxx) as an AXI4-Lite master. An access is
taken from EX into MEM like a cached one; there it stalls the pipeline
(DMemStall) through its read or write, then answers in the cycle MEM moves
on: the word, and whether the slave returned an error - a load or store
access fault. Only from MEM: nothing can cancel the instruction there any
more, so a store never reaches a peripheral twice.
*/
module io_port #(parameter int XLEN = 32) (

    input  logic              clk,
    input  logic              rst,

    // the access in EX, taken when the pipeline moves on (advance)
    input  logic              advance,  // !DMemStall
    input  logic              read,
    input  logic              write,
    input  logic [XLEN-1:0]   addr,
    input  logic [XLEN-1:0]   wdata,    // the value in its low bits
    input  logic [XLEN/8-1:0] be,

    // the answer, for the access in MEM
    output logic              sel,      // the access in MEM is an I/O one...
    output logic              stall,    // 	not answered yet
    output logic [XLEN-1:0]   rdata,
    output logic              fault,    // 	the slave returned an error

    // AXI4-Lite
    output logic [XLEN-1:0]   awaddr,
    output logic [2:0]        awprot,
    output logic              awvalid,
    input  logic              awready,

    output logic [XLEN-1:0]   wdata_o,
    output logic [XLEN/8-1:0] wstrb,
    output logic              wvalid,
    input  logic              wready,

    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [1:0]        bresp,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic              bvalid,
    output logic              bready,

    output logic [XLEN-1:0]   araddr,
    output logic [2:0]        arprot,
    output logic              arvalid,
    input  logic              arready,

    input  logic [XLEN-1:0]   rdata_i,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [1:0]        rresp,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic              rvalid,
    output logic              rready

);

    // The access in MEM
    logic              m_read, m_write;
    logic [XLEN-1:0]   m_addr, m_wdata;
    logic [XLEN/8-1:0] m_be;

    // A store's value, copied to every byte lane its enables could pick
    logic [XLEN-1:0] wrep;

    always_comb begin
        case (be)
            4'b0001, 4'b0010, 4'b0100, 4'b1000: wrep = {(XLEN/8){wdata[7:0]}};
            4'b0011, 4'b1100:                   wrep = {(XLEN/16){wdata[15:0]}};
            default:                            wrep = wdata;
        endcase
    end

    always_ff @(posedge clk) begin

        if (rst) begin
            m_read  <= 1'b0;
            m_write <= 1'b0;
        end

        else if (advance) begin
            m_read  <= read;
            m_write <= write;
        end

        if (advance) begin
            m_addr  <= addr;
            m_wdata <= wrep;
            m_be    <= be;
        end

    end

    // The transaction: address and data handed over, then the response
    typedef enum logic [1:0] { IDLE, BUSY, DONE } state_t;
    state_t state;

    logic aw_done, w_done, ar_done, err;

    assign sel   = m_read || m_write;
    assign stall = sel && state != DONE;

    assign awaddr  = m_addr;
    assign araddr  = m_addr;
    assign awprot  = 3'b001; // data, secure, privileged
    assign arprot  = 3'b001;
    assign wdata_o = m_wdata;
    assign wstrb   = m_be;

    assign awvalid = m_write && state != DONE && !aw_done;
    assign wvalid  = m_write && state != DONE && !w_done;
    assign arvalid = m_read && state != DONE && !ar_done;
    assign bready  = m_write && state == BUSY;
    assign rready  = m_read && state == BUSY;

    always_ff @(posedge clk) begin

        if (rst) begin

            state   <= IDLE;
            aw_done <= 1'b0;
            w_done  <= 1'b0;
            ar_done <= 1'b0;

        end

        else begin

            case (state)

                IDLE: if (sel) begin
                    aw_done <= awvalid && awready;
                    w_done  <= wvalid && wready;
                    ar_done <= arvalid && arready;
                    state   <= BUSY;
                end

                BUSY: begin
                    if (awvalid && awready) aw_done <= 1'b1;
                    if (wvalid && wready)   w_done  <= 1'b1;
                    if (arvalid && arready) ar_done <= 1'b1;
                    if ((m_write && bvalid) || (m_read && rvalid)) begin
                        rdata <= rdata_i;
                        err   <= m_write ? bresp[1] : rresp[1];
                        state <= DONE;
                    end
                end

                // answered: until MEM moves on, nothing is sent again
                default: if (advance) begin
                    aw_done <= 1'b0;
                    w_done  <= 1'b0;
                    ar_done <= 1'b0;
                    state   <= IDLE;
                end

            endcase

        end

    end

    assign fault = sel && state == DONE && err;

endmodule // io_port
