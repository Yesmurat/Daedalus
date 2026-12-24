/*
LRU replacement for a WAYS-way cache (1, 2 or 4). Each set ranks its ways,
0 the most recent; a touch makes a way rank 0 and ages the more recent
ones. The victim is the lowest invalid way, else the one ranked WAYS-1.
*/
module cache_lru #(

    parameter int SETS = 64,
    parameter int WAYS = 2

) (

    input  logic                                       clk,
    input  logic                                       rst,

    // a way was used
    input  logic                                       touch,
    input  logic [$clog2(SETS)-1:0]                    touch_set,
    input  logic [(WAYS > 1 ? $clog2(WAYS) - 1 : 0):0] touch_way,

    // the way a miss in this set would replace
    input  logic [$clog2(SETS)-1:0]                    victim_set,
    input  logic [WAYS-1:0]                            valid, // its ways' valid bits
    output logic [(WAYS > 1 ? $clog2(WAYS) - 1 : 0):0] victim

);

    if (WAYS != 1 && WAYS != 2 && WAYS != 4) begin : g_bad
        $error("cache_lru: WAYS must be 1, 2 or 4");
    end

    if (WAYS == 1) begin : g_direct

        assign victim = '0;

    end

    else begin : g_lru

        localparam int WW = $clog2(WAYS);

        logic [WW-1:0] rank [SETS][WAYS];

        // A block per set, so no loop is over every set: Verilator 5.020
        // can't unroll one that long
        for (genvar s = 0; s < SETS; s++) begin : g_set

            always_ff @(posedge clk) begin

                if (rst) begin
                    for (int w = 0; w < WAYS; w++)
                        rank[s][w] <= WW'(w);
                end

                else if (touch && touch_set == $clog2(SETS)'(s)) begin
                    for (int w = 0; w < WAYS; w++)
                        if (WW'(w) == touch_way)
                            rank[s][w] <= '0;
                        else if (rank[s][w] < rank[s][touch_way])
                            rank[s][w] <= rank[s][w] + 1'b1;
                end

            end

        end

        always_comb begin

            victim = '0;
            for (int w = 0; w < WAYS; w++)
                if (rank[victim_set][w] == WW'(WAYS - 1)) victim = WW'(w);
            for (int w = WAYS - 1; w >= 0; w--)
                if (!valid[w]) victim = WW'(w);

        end

    end

endmodule // cache_lru
