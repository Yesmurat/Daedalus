// Formal properties of the core's I/O port (rtl/bus/io_port.sv), proven
// with SymbiYosys (io_port.sby). Every input is free each cycle, except
// that the pipeline advances only when the port isn't stalling it, and the
// slave keeps the AXI4-Lite rules (assumed); the port must:
//
//   - hold each VALID, and what it carries, until READY;
//   - make each access taken into MEM exactly one AXI4-Lite access - a
//     store reaches the peripheral once, never twice, never unasked - with
//     its address, byte lanes and enables;
//   - stall MEM until the answer, then give its word and whether it was
//     an error.
module io_port_formal (input logic clk);

    localparam int XLEN = 64;

    // Free inputs
    (* anyseq *) logic        rst, advance, read, write;
    (* anyseq *) logic [XLEN-1:0] addr, wdata;
    (* anyseq *) logic [7:0]      be;
    (* anyseq *) logic        awready, wready, bvalid, arready, rvalid;
    (* anyseq *) logic [1:0]  bresp, rresp;
    (* anyseq *) logic [XLEN-1:0] rdata_i;

    logic        sel, stall, fault, awvalid, wvalid, bready, arvalid, rready;
    logic [XLEN-1:0] rdata, awaddr, wdata_o, araddr;
    logic [7:0]      wstrb;
    logic [2:0]  awprot, arprot;

    io_port #(.XLEN(XLEN)) dut (

        .clk     ( clk     ),
        .rst     ( rst     ),
        .advance ( advance ),
        .read    ( read    ),
        .write   ( write   ),
        .addr    ( addr    ),
        .wdata   ( wdata   ),
        .be      ( be      ),
        .sel     ( sel     ),
        .stall   ( stall   ),
        .rdata   ( rdata   ),
        .fault   ( fault   ),
        .awaddr  ( awaddr  ),
        .awprot  ( awprot  ),
        .awvalid ( awvalid ),
        .awready ( awready ),
        .wdata_o ( wdata_o ),
        .wstrb   ( wstrb   ),
        .wvalid  ( wvalid  ),
        .wready  ( wready  ),
        .bresp   ( bresp   ),
        .bvalid  ( bvalid  ),
        .bready  ( bready  ),
        .araddr  ( araddr  ),
        .arprot  ( arprot  ),
        .arvalid ( arvalid ),
        .arready ( arready ),
        .rdata_i ( rdata_i ),
        .rresp   ( rresp   ),
        .rvalid  ( rvalid  ),
        .rready  ( rready  )

    );

    logic past_valid = 1'b0;
    always_ff @(posedge clk) past_valid <= 1'b1;

    // The pipeline: reset first; it moves on only if the port lets it; one
    // access at a time (a load or a store)
    always_comb begin
        if (!past_valid) assume (rst);
        if (stall)       assume (!advance);
        assume (!(read && write));
    end

    // ----------------------------------------------------------------
    // The access taken into MEM, and what's been sent for it
    logic        m_rd, m_wr;
    logic [XLEN-1:0] m_addr, m_rep;
    logic [7:0]      m_be;
    logic        aw_n, w_n, ar_n;   // handshakes for it, so far
    logic        b_owed, r_owed, answered;
    logic [XLEN-1:0] ans_data;
    logic        ans_err;

    logic [XLEN-1:0] rep;
    always_comb
        case (be)
            8'h01, 8'h02, 8'h04, 8'h08, 8'h10, 8'h20, 8'h40, 8'h80: rep = {8{wdata[7:0]}};
            8'h03, 8'h0c, 8'h30, 8'hc0:                             rep = {4{wdata[15:0]}};
            8'h0f, 8'hf0:                                           rep = {2{wdata[31:0]}};
            default:                                                rep = wdata;
        endcase

    always_ff @(posedge clk) begin

        if (rst) begin

            m_rd     <= 1'b0;
            m_wr     <= 1'b0;
            aw_n     <= 1'b0;
            w_n      <= 1'b0;
            ar_n     <= 1'b0;
            b_owed   <= 1'b0;
            r_owed   <= 1'b0;
            answered <= 1'b0;

        end

        else begin

            if (awvalid && awready) aw_n <= 1'b1;
            if (wvalid && wready)   w_n  <= 1'b1;
            if (arvalid && arready) begin
                ar_n   <= 1'b1;
                r_owed <= 1'b1;
            end
            if ((aw_n || (awvalid && awready)) && (w_n || (wvalid && wready)) && !b_owed && !answered && m_wr)
                b_owed <= 1'b1;
            if (bvalid && bready) begin
                b_owed   <= 1'b0;
                answered <= 1'b1;
                ans_err  <= bresp[1];
            end
            if (rvalid && rready) begin
                r_owed   <= 1'b0;
                answered <= 1'b1;
                ans_data <= rdata_i;
                ans_err  <= rresp[1];
            end

            if (advance) begin
                m_rd     <= read;
                m_wr     <= write;
                m_addr   <= addr;
                m_rep    <= rep;
                m_be     <= be;
                aw_n     <= 1'b0;
                w_n      <= 1'b0;
                ar_n     <= 1'b0;
                answered <= 1'b0;
            end

        end

    end

    // The slave keeps the rules (assumed): answers only what's owed, holds them
    logic b_wait, r_wait;
    logic [XLEN+1:0] r_q;
    logic [1:0]  b_q;

    always_ff @(posedge clk) begin
        b_wait <= !rst && bvalid && !bready;
        r_wait <= !rst && rvalid && !rready;
        b_q    <= bresp;
        r_q    <= {rdata_i, rresp};
    end

    always_comb begin
        if (rst || !b_owed) assume (!bvalid);
        if (rst || !r_owed) assume (!rvalid);
        if (b_wait) assume (bvalid && bresp == b_q);
        if (r_wait) assume (rvalid && {rdata_i, rresp} == r_q);
    end

    // ----------------------------------------------------------------
    // The port's obligations
    logic aw_wait, w_wait, ar_wait;
    logic [XLEN-1:0] aw_q, ar_q;
    logic [XLEN+7:0] w_q;

    always_ff @(posedge clk) begin
        aw_wait <= !rst && awvalid && !awready;
        w_wait  <= !rst && wvalid && !wready;
        ar_wait <= !rst && arvalid && !arready;
        aw_q    <= awaddr;
        ar_q    <= araddr;
        w_q     <= {wdata_o, wstrb};
    end

    always_comb if (past_valid && !rst) begin

        // VALID held with its payload until READY
        if (aw_wait) assert (awvalid && awaddr == aw_q);
        if (w_wait)  assert (wvalid && {wdata_o, wstrb} == w_q);
        if (ar_wait) assert (arvalid && araddr == ar_q);

        // Only for the access in MEM, each channel once, carrying it
        if (awvalid) assert (m_wr && !aw_n && !answered && awaddr == m_addr);
        if (wvalid)  assert (m_wr && !w_n && !answered && wdata_o == m_rep && wstrb == m_be);
        if (arvalid) assert (m_rd && !ar_n && !answered && araddr == m_addr);

        // MEM is held until the answer, then given it
        assert (sel == (m_rd || m_wr));
        if (sel && !answered) assert (stall);
        if (sel && answered) begin
            assert (!stall && fault == ans_err);
            if (m_rd) assert (rdata == ans_data);
        end

        if (!sel) assert (!stall && !fault);

    end

endmodule // io_port_formal
