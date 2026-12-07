// Least-recently-used replacement for a WAYS-way cache (1, 2 or 4 ways).
//
// Each set keeps a rank per way, 0 the most recently used: the ranks are
// always a permutation of 0..WAYS-1. Touching a way - a hit, or a fill
// completing - makes it rank 0 and moves each way that was more recent one
// rank older. The victim for a miss is an invalid way if the set has one
// (the lowest-numbered), else the way ranked WAYS-1.
//
// With one way there's nothing to choose: the victim is way 0 and no state
// is kept.
module cache_lru #(

    parameter int SETS = 64,
    parameter int WAYS = 2

) (

    input  logic                        clk,
    input  logic                        rst,

    // a way was used
    input  logic                        touch,
    input  logic [$clog2(SETS)-1:0]     touch_set,
    input  logic [(WAYS > 1 ? $clog2(WAYS) - 1 : 0):0] touch_way,

    // the way a miss in this set would replace
    input  logic [$clog2(SETS)-1:0]     set,
    input  logic [WAYS-1:0]             valid,  // its ways' valid bits
    output logic [(WAYS > 1 ? $clog2(WAYS) - 1 : 0):0] victim

);

    if (WAYS != 1 && WAYS != 2 && WAYS != 4) begin : g_bad
        $error("cache_lru: WAYS must be 1, 2 or 4");
    end

    if (WAYS == 1) begin : g_direct

        assign victim = '0;

    end else begin : g_lru

        localparam int WW = $clog2(WAYS);

        logic [WW-1:0] rank [SETS][WAYS];

        always_ff @(posedge clk) begin
            if (rst) begin
                for (int s = 0; s < SETS; s++)
                    for (int w = 0; w < WAYS; w++)
                        rank[s][w] <= WW'(w);
            end else if (touch) begin
                for (int w = 0; w < WAYS; w++)
                    if (WW'(w) == touch_way)
                        rank[touch_set][w] <= '0;
                    else if (rank[touch_set][w] < rank[touch_set][touch_way])
                        rank[touch_set][w] <= rank[touch_set][w] + 1'b1;
            end
        end

        always_comb begin
            victim = '0;
            for (int w = 0; w < WAYS; w++)
                if (rank[set][w] == WW'(WAYS - 1)) victim = WW'(w);
            for (int w = WAYS - 1; w >= 0; w--)
                if (!valid[w]) victim = WW'(w);
        end

    end

endmodule // cache_lru
