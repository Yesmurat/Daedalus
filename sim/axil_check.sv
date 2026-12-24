// Checks an AXI4-Lite link - the core's I/O port to the peripherals - every
// cycle, in simulation (built with --assert): a failure stops the run.
//
//   - each channel's VALID stays up, and what it carries steady, until
//     READY, and is low in reset;
//   - a response only when one is owed;
//   - the core's own rule (rtl/bus/io_port.sv): one access at a time.
//
// Error responses are allowed: they're how an access fault arrives.
module axil_check #(parameter int XLEN = 64) (

    input logic              clk,
    input logic              rst,

    input logic [XLEN-1:0]   awaddr,
    input logic              awvalid,
    input logic              awready,
    input logic [XLEN-1:0]   wdata,
    input logic [XLEN/8-1:0] wstrb,
    input logic              wvalid,
    input logic              wready,
    input logic [1:0]        bresp,
    input logic              bvalid,
    input logic              bready,
    input logic [XLEN-1:0]   araddr,
    input logic              arvalid,
    input logic              arready,
    input logic [XLEN-1:0]   rdata,
    input logic [1:0]        rresp,
    input logic              rvalid,
    input logic              rready

);

    logic                   aw_wait, w_wait, b_wait, ar_wait, r_wait;
    logic [XLEN-1:0]        aw_q, ar_q;
    logic [XLEN+XLEN/8-1:0] w_q;
    logic [1:0]             b_q;
    logic [XLEN+1:0]        r_q;

    logic aw_seen, w_seen, b_owed, r_owed;

    always_ff @(posedge clk) begin

        if (rst) begin

            aw_wait <= 1'b0;
            w_wait  <= 1'b0;
            b_wait  <= 1'b0;
            ar_wait <= 1'b0;
            r_wait  <= 1'b0;
            aw_seen <= 1'b0;
            w_seen  <= 1'b0;
            b_owed  <= 1'b0;
            r_owed  <= 1'b0;

        end

        else begin

            // VALID held with its payload until READY
            if (aw_wait) assert (awvalid && awaddr == aw_q)
                else $fatal(1, "AXI4-Lite: AW dropped or changed before AWREADY");
            if (w_wait)  assert (wvalid && {wdata, wstrb} == w_q)
                else $fatal(1, "AXI4-Lite: W dropped or changed before WREADY");
            if (b_wait)  assert (bvalid && bresp == b_q)
                else $fatal(1, "AXI4-Lite: B dropped or changed before BREADY");
            if (ar_wait) assert (arvalid && araddr == ar_q)
                else $fatal(1, "AXI4-Lite: AR dropped or changed before ARREADY");
            if (r_wait)  assert (rvalid && {rdata, rresp} == r_q)
                else $fatal(1, "AXI4-Lite: R dropped or changed before RREADY");

            aw_wait <= awvalid && !awready;
            w_wait  <= wvalid && !wready;
            b_wait  <= bvalid && !bready;
            ar_wait <= arvalid && !arready;
            r_wait  <= rvalid && !rready;
            aw_q    <= awaddr;
            ar_q    <= araddr;
            w_q     <= {wdata, wstrb};
            b_q     <= bresp;
            r_q     <= {rdata, rresp};

            // One access at a time
            if (arvalid) assert (!b_owed && !r_owed && !aw_seen && !w_seen)
                else $fatal(1, "AXI4-Lite: a read while another access is under way");
            if (awvalid && !aw_seen) assert (!b_owed && !r_owed)
                else $fatal(1, "AXI4-Lite: a write while another access is under way");

            // A write's address and data, then its response; a read's
            if (awvalid && awready) aw_seen <= 1'b1;
            if (wvalid && wready)   w_seen  <= 1'b1;

            if ((aw_seen || (awvalid && awready)) && (w_seen || (wvalid && wready))) begin
                aw_seen <= 1'b0;
                w_seen  <= 1'b0;
                b_owed  <= 1'b1;
            end

            if (arvalid && arready) r_owed <= 1'b1;

            if (bvalid) assert (b_owed)
                else $fatal(1, "AXI4-Lite: a write response with none owed");
            if (rvalid) assert (r_owed)
                else $fatal(1, "AXI4-Lite: read data with none owed");

            if (bvalid && bready) b_owed <= 1'b0;
            if (rvalid && rready) r_owed <= 1'b0;

        end

    end

endmodule // axil_check
