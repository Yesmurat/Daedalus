// Formal properties of the core's AXI4 master (rtl/bus/axi4_master.sv),
// proven with SymbiYosys (axi4_master.sby). Every input is free each cycle,
// except that the slave keeps the AXI4 rules (assumed); the master must:
//
//   - hold each VALID, and what it carries, until READY;
//   - send what the caches' bus gave it: a request's address, kind and
//     length, a word write's data and byte enables, and a line write's
//     words in order (each given on req_wdata a cycle apart after it's
//     taken);
//   - number a write's W beats AWLEN + 1, WLAST on the last only;
//   - one transaction at a time, ID 0, 32-bit beats, reads wrapping and writes incrementing; no
//     read until the last write's response;
//   - hand a read's beats straight back to the bus.
module axi4_master_formal #(parameter int LINE_WORDS = 4) (input logic clk);

    // Free inputs
    (* anyseq *) logic        rst, req_valid, req_write, req_line, req_inst;
    (* anyseq *) logic [31:0] req_addr, req_wdata;
    (* anyseq *) logic [3:0]  req_be;
    (* anyseq *) logic        awready, wready, arready, bvalid, rvalid, rlast, bid, rid;
    (* anyseq *) logic [1:0]  bresp, rresp;
    (* anyseq *) logic [31:0] rdata;

    logic        req_ready, resp_valid;
    logic [31:0] resp_data;
    logic        awid, awlock, awvalid, wlast, wvalid, bready, arid, arlock, arvalid, rready;
    logic [31:0] awaddr, araddr, wdata;
    logic [7:0]  awlen, arlen;
    logic [2:0]  awsize, arsize, awprot, arprot;
    logic [1:0]  awburst, arburst;
    logic [3:0]  awcache, arcache, wstrb;

    axi4_master #(.LINE_WORDS(LINE_WORDS)) dut (

        .clk        ( clk        ),
        .rst        ( rst        ),
        .req_valid  ( req_valid  ),
        .req_ready  ( req_ready  ),
        .req_write  ( req_write  ),
        .req_line   ( req_line   ),
        .req_inst   ( req_inst   ),
        .req_addr   ( req_addr   ),
        .req_wdata  ( req_wdata  ),
        .req_be     ( req_be     ),
        .resp_valid ( resp_valid ),
        .resp_data  ( resp_data  ),
        .awid       ( awid       ),
        .awaddr     ( awaddr     ),
        .awlen      ( awlen      ),
        .awsize     ( awsize     ),
        .awburst    ( awburst    ),
        .awlock     ( awlock     ),
        .awcache    ( awcache    ),
        .awprot     ( awprot     ),
        .awvalid    ( awvalid    ),
        .awready    ( awready    ),
        .wdata      ( wdata      ),
        .wstrb      ( wstrb      ),
        .wlast      ( wlast      ),
        .wvalid     ( wvalid     ),
        .wready     ( wready     ),
        .bid        ( bid        ),
        .bresp      ( bresp      ),
        .bvalid     ( bvalid     ),
        .bready     ( bready     ),
        .arid       ( arid       ),
        .araddr     ( araddr     ),
        .arlen      ( arlen      ),
        .arsize     ( arsize     ),
        .arburst    ( arburst    ),
        .arlock     ( arlock     ),
        .arcache    ( arcache    ),
        .arprot     ( arprot     ),
        .arvalid    ( arvalid    ),
        .arready    ( arready    ),
        .rid        ( rid        ),
        .rresp      ( rresp      ),
        .rdata      ( rdata      ),
        .rlast      ( rlast      ),
        .rvalid     ( rvalid     ),
        .rready     ( rready     )

    );

    // ----------------------------------------------------------------
    // Reset first
    logic past_valid = 1'b0;
    always_ff @(posedge clk) past_valid <= 1'b1;

    always_comb if (!past_valid) assume (rst);

    // ----------------------------------------------------------------
    // What the master owes, from what the bus handed over
    logic        busy_r, busy_w, b_owed;  // a read, a write under way; its response
    logic        t_inst, t_line;
    logic [31:0] t_addr, t_wdata;
    logic [3:0]  t_be;
    logic [31:0] line_words [LINE_WORDS];
    logic [3:0]  given, sent, r_beats;    // a line write's words given, sent; a read's beats
    logic        aw_sent, ar_sent;

    wire take = req_valid && req_ready;

    always_ff @(posedge clk) begin

        if (rst) begin

            busy_r  <= 1'b0;
            busy_w  <= 1'b0;
            b_owed  <= 1'b0;
            given   <= '0;
            sent    <= '0;
            r_beats <= '0;
            aw_sent <= 1'b0;
            ar_sent <= 1'b0;

        end

        else begin

            if (take) begin
                busy_r  <= !req_write;
                busy_w  <= req_write;
                t_inst  <= req_inst;
                t_line  <= req_line;
                t_addr  <= req_addr;
                t_wdata <= req_wdata;
                t_be    <= req_be;
                given   <= '0;
                sent    <= '0;
                r_beats <= '0;
                aw_sent <= awvalid && awready;
                ar_sent <= arvalid && arready;
                if (req_write && !req_line && wvalid && wready) sent <= 4'd1;
                // a word write handed over whole at once: its response is owed
                if (req_write && !req_line && awvalid && awready && wvalid && wready) begin
                    busy_w <= 1'b0;
                    b_owed <= 1'b1;
                end
            end

            // a line write's words, on the bus the cycles after it's taken
            if (busy_w && t_line && given < 4'(LINE_WORDS)) begin
                line_words[given[$clog2(LINE_WORDS)-1:0]] <= req_wdata;
                given <= given + 1'b1;
            end

            if (!take && awvalid && awready) aw_sent <= 1'b1;
            if (!take && arvalid && arready) ar_sent <= 1'b1;
            if (!take && wvalid && wready)   sent    <= sent + 1'b1;

            if (busy_w && (aw_sent || (awvalid && awready))
                && ((sent == 4'(t_line ? LINE_WORDS : 1)) || (wvalid && wready && wlast))) begin
                busy_w <= 1'b0;
                b_owed <= 1'b1;
            end

            if (bvalid && bready) b_owed <= 1'b0;

            if (rvalid && rready) begin
                r_beats <= r_beats + 1'b1;
                if (rlast) busy_r <= 1'b0;
            end

        end

    end

    // ----------------------------------------------------------------
    // The slave keeps the rules (assumed)
    logic r_wait, b_wait;
    logic [33:0] r_q;
    logic [1:0]  b_q;

    always_ff @(posedge clk) begin
        r_wait <= !rst && rvalid && !rready;
        b_wait <= !rst && bvalid && !bready;
        r_q    <= {rdata, rresp};
        b_q    <= bresp;
    end

    always_comb begin
        if (rst) assume (!rvalid && !bvalid);
        if (rvalid) assume (busy_r && ar_sent && !take);
        if (rvalid) assume (rlast == (r_beats == 4'(LINE_WORDS - 1)));
        if (bvalid) assume (b_owed);
        if (r_wait) assume (rvalid && {rdata, rresp} == r_q);
        if (b_wait) assume (bvalid && bresp == b_q);
    end

    // ----------------------------------------------------------------
    // The master's obligations
    logic aw_wait, w_wait, ar_wait;
    logic [44:0] aw_q, ar_q;
    logic [36:0] w_q;

    always_ff @(posedge clk) begin
        aw_wait <= !rst && awvalid && !awready;
        w_wait  <= !rst && wvalid && !wready;
        ar_wait <= !rst && arvalid && !arready;
        aw_q    <= {awaddr, awlen, awsize, awburst};
        ar_q    <= {araddr, arlen, arsize, arburst};
        w_q     <= {wdata, wstrb, wlast};
    end

    always_comb if (past_valid && !rst) begin

        // VALID held with its payload until READY
        if (aw_wait) assert (awvalid && {awaddr, awlen, awsize, awburst} == aw_q);
        if (w_wait)  assert (wvalid && {wdata, wstrb, wlast} == w_q);
        if (ar_wait) assert (arvalid && {araddr, arlen, arsize, arburst} == ar_q);

        // Fixed fields
        assert (awid == 1'b0 && arid == 1'b0);
        assert (awsize == 3'b010 && arsize == 3'b010);
        assert (awburst == 2'b01 && arburst == 2'b10);

        // One transaction at a time; reads wait for the last write's response
        if (arvalid) assert ((take && !req_write) || (busy_r && !b_owed && !busy_w));
        if (awvalid) assert ((take && req_write) || (busy_w && !b_owed && !busy_r));
        if (wvalid)  assert ((take && req_write && !req_line) || busy_w);
        if (!take && (busy_r || busy_w || b_owed)) assert (!req_ready);

        // What was handed over: a read's address and length...
        if (arvalid && take)  assert (araddr == req_addr && arlen == 8'(LINE_WORDS - 1) && arprot[2] == req_inst);
        if (arvalid && !take) assert (araddr == t_addr && arlen == 8'(LINE_WORDS - 1) && arprot[2] == t_inst);

        // ...a write's address, length, and data
        if (awvalid && take)  assert (awaddr == req_addr && awlen == (req_line ? 8'(LINE_WORDS - 1) : 8'd0));
        if (awvalid && !take) assert (awaddr == t_addr && awlen == (t_line ? 8'(LINE_WORDS - 1) : 8'd0));
        if (wvalid && take)   assert (wdata == req_wdata && wstrb == req_be && wlast);
        if (wvalid && !take && !t_line) assert (wdata == t_wdata && wstrb == t_be && wlast && sent == 4'd0);
        if (wvalid && !take && t_line) begin
            assert (sent < 4'(LINE_WORDS) && wstrb == 4'hf && wlast == (sent == 4'(LINE_WORDS - 1)));
            assert (sent < given ? wdata == line_words[sent[$clog2(LINE_WORDS)-1:0]]
                                 : sent == given && wdata == req_wdata);
        end

        // A read's beats go straight back
        assert (resp_valid == (rvalid && rready) && resp_data == rdata);
        if (rvalid) assert (rready);

    end

endmodule // axi4_master_formal
