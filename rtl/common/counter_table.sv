/*
Two-bit counters, untagged and indexed by PC[IW+1:2], that learn when a branch
goes against the static rule (backward taken, forward not). Each is read a
cycle ahead, with the address fetch moves to, and written a cycle after EX
resolves the branch.
*/
module counter_table #(

    parameter int XLEN    = 64,
    parameter int ENTRIES = 128 // a power of two

) (

    input  logic            clk,

    // Read
    input  logic [XLEN-1:0] fetch_addr,      // the PC fetch moves to next cycle
    output logic [1:0]      counter,         // its counter, a cycle later

    // Update, from a conditional branch resolved in EX
    input  logic            update,          // a branch on the right path is in EX
    input  logic [XLEN-1:0] update_pc,
    input  logic            update_backward, // its offset is negative
    input  logic            update_taken,    // its outcome
    input  logic [1:0]      update_counter   // its counter as read at fetch

);

    localparam int IW = $clog2(ENTRIES);

    logic [1:0] table_mem [ENTRIES];

    // Zero in simulation only; synthesis and formal leave it arbitrary, as
    // what the table predicts must never change what the core computes
`ifndef RISCV_FORMAL
    initial
        for (int i = 0; i < ENTRIES; i++) table_mem[i] = 2'b00;
`endif

    always_ff @(posedge clk) counter <= table_mem[fetch_addr[IW+1:2]];

    // Count towards "disagree" when the outcome went against the static rule
    logic          disagree;
    logic [1:0]    next_counter;
    logic          we_q;
    logic [IW-1:0] waddr_q;
    logic [1:0]    wdata_q;

    assign disagree = (update_taken != update_backward);

    always_comb begin

        if (disagree) next_counter = (update_counter == 2'b11) ? 2'b11 : update_counter + 2'b01;
        else          next_counter = (update_counter == 2'b00) ? 2'b00 : update_counter - 2'b01;

    end

    always_ff @(posedge clk) begin

        we_q    <= update;
        waddr_q <= update_pc[IW+1:2];
        wdata_q <= next_counter;

        if (we_q) table_mem[waddr_q] <= wdata_q;

    end

endmodule // counter_table
