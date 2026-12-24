// Checks an AXI4 link - the core's master to main memory - every cycle, in
// simulation (built with --assert): a failure stops the run.
//
//   - each channel's VALID stays up, and what it carries steady, until
//     READY (AXI4: A3.2.1), and is low in reset;
//   - a write's W beats number its AWLEN + 1, WLAST on the last only; a
//     read's R beats the same with RLAST; a response only when one is
//     owed;
//   - the core's own rules (rtl/bus/axi4_master.sv): one transaction at a
//     time, XLEN-bit beats, reads wrapping from an aligned word, writes
//     incrementing, ID 0;
//   - OKAY on every response: the core doesn't act on an error to a line
//     fill or write-back yet (plan.md, Phase 13), so one is a failure here;
//   - W taken with or after its address, as by this project's slaves
//     (AXI4 allows before, which this doesn't track).
module axi4_check #(parameter int XLEN = 64) (

    input logic              clk,
    input logic              rst,

    input logic              awid,
    input logic [XLEN-1:0]   awaddr,
    input logic [7:0]        awlen,
    input logic [2:0]        awsize,
    input logic [1:0]        awburst,
    input logic              awvalid,
    input logic              awready,
    input logic [XLEN-1:0]   wdata,
    input logic [XLEN/8-1:0] wstrb,
    input logic              wlast,
    input logic              wvalid,
    input logic              wready,
    input logic [1:0]        bresp,
    input logic              bvalid,
    input logic              bready,
    input logic              arid,
    input logic [XLEN-1:0]   araddr,
    input logic [7:0]        arlen,
    input logic [2:0]        arsize,
    input logic [1:0]        arburst,
    input logic              arvalid,
    input logic              arready,
    input logic [XLEN-1:0]   rdata,
    input logic [1:0]        rresp,
    input logic              rlast,
    input logic              rvalid,
    input logic              rready

);

    // Last cycle's view, for stability
    logic                 aw_wait, w_wait, b_wait, ar_wait, r_wait;
    logic [XLEN+13:0]     aw_q, ar_q;
    logic [XLEN+XLEN/8:0] w_q;
    logic [1:0]           b_q;
    logic [XLEN+2:0]      r_q;

    // The transaction under way
    logic       in_write, in_read, w_owed, b_owed;
    logic [8:0] w_beats, w_need, r_beats, r_need;

    always_ff @(posedge clk) begin

        if (rst) begin

            aw_wait  <= 1'b0;
            w_wait   <= 1'b0;
            b_wait   <= 1'b0;
            ar_wait  <= 1'b0;
            r_wait   <= 1'b0;
            in_write <= 1'b0;
            in_read  <= 1'b0;
            w_owed   <= 1'b0;
            b_owed   <= 1'b0;
            w_beats  <= '0;
            r_beats  <= '0;

        end

        else begin

            // VALID held with its payload until READY
            if (aw_wait) assert (awvalid && {awid, awaddr, awlen, awsize, awburst} == aw_q)
                else $fatal(1, "AXI4: AW dropped or changed before AWREADY");
            if (w_wait)  assert (wvalid && {wdata, wstrb, wlast} == w_q)
                else $fatal(1, "AXI4: W dropped or changed before WREADY");
            if (b_wait)  assert (bvalid && bresp == b_q)
                else $fatal(1, "AXI4: B dropped or changed before BREADY");
            if (ar_wait) assert (arvalid && {arid, araddr, arlen, arsize, arburst} == ar_q)
                else $fatal(1, "AXI4: AR dropped or changed before ARREADY");
            if (r_wait)  assert (rvalid && {rdata, rresp, rlast} == r_q)
                else $fatal(1, "AXI4: R dropped or changed before RREADY");

            aw_wait <= awvalid && !awready;
            w_wait  <= wvalid && !wready;
            b_wait  <= bvalid && !bready;
            ar_wait <= arvalid && !arready;
            r_wait  <= rvalid && !rready;
            aw_q    <= {awid, awaddr, awlen, awsize, awburst};
            ar_q    <= {arid, araddr, arlen, arsize, arburst};
            w_q     <= {wdata, wstrb, wlast};
            b_q     <= bresp;
            r_q     <= {rdata, rresp, rlast};

            // The core's requests: one at a time, words, incrementing, ID 0
            if (awvalid) assert (!in_read && !b_owed && awid == 1'b0 && awsize == 3'($clog2(XLEN / 8)) && awburst == 2'b01)
                else $fatal(1, "AXI4: a write address outside the core's rules");
            if (arvalid) assert (!in_write && !in_read && arid == 1'b0 && arsize == 3'($clog2(XLEN / 8)) && arburst == 2'b10
                && (arlen == 8'd1 || arlen == 8'd3 || arlen == 8'd7 || arlen == 8'd15)
                && araddr[$clog2(XLEN / 8)-1:0] == '0)
                else $fatal(1, "AXI4: a read address outside the core's rules");

            // A write: its address and its data beats, then one response
            if (awvalid && awready) begin
                in_write <= 1'b1;
                w_need   <= 9'(awlen) + 9'd1;
                w_owed   <= 1'b1;
            end

            if (wvalid) assert (in_write || awvalid)
                else $fatal(1, "AXI4: W data with no write under way");

            // (AXI4 lets a slave take W before AW; ours take it with or after)
            if (wvalid && wready) assert (in_write || (awvalid && awready))
                else $fatal(1, "AXI4: W taken before its address: not tracked here");

            if (wvalid && wready) begin
                logic [8:0] need;
                need = (awvalid && awready) ? 9'(awlen) + 9'd1 : w_need;
                assert (wlast == (w_beats + 9'd1 == need))
                    else $fatal(1, "AXI4: WLAST not on the burst's last beat (beat %0d of %0d)", w_beats + 1, need);
                w_beats <= wlast ? '0 : w_beats + 1'b1;
                if (wlast) begin
                    w_owed <= 1'b0;
                    b_owed <= 1'b1;
                end
            end

            if (bvalid) assert (b_owed)
                else $fatal(1, "AXI4: a write response with none owed");
            if (bvalid) assert (bresp == 2'b00)
                else $fatal(1, "AXI4: write response %0d to a write-back or word write", bresp);

            if (bvalid && bready) begin
                b_owed   <= 1'b0;
                in_write <= 1'b0;
            end

            // A read: its address, then its beats
            if (arvalid && arready) begin
                in_read <= 1'b1;
                r_need  <= 9'(arlen) + 9'd1;
            end

            if (rvalid) assert (in_read)
                else $fatal(1, "AXI4: read data with no read under way");
            if (rvalid) assert (rresp == 2'b00)
                else $fatal(1, "AXI4: read response %0d to a line fill", rresp);

            if (rvalid && rready) begin
                assert (rlast == (r_beats + 9'd1 == r_need))
                    else $fatal(1, "AXI4: RLAST not on the burst's last beat (beat %0d of %0d)", r_beats + 1, r_need);
                r_beats <= rlast ? '0 : r_beats + 1'b1;
                if (rlast) in_read <= 1'b0;
            end

        end

    end

endmodule // axi4_check
