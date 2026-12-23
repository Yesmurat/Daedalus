/*
An adder with carry-in, of a chosen shape (a study's: bench/studies/ex_block).
KIND 0 leaves it to the synthesis tool's +, 1 is Kogge-Stone (log2 levels,
fan-out 2, most wires), 2 is Sklansky (log2 levels, fan-out up to half the
width, fewest cells).
*/
module prefix_adder #(parameter int XLEN = 64, parameter int KIND = 0) (

    input  logic [XLEN-1:0] a,
    input  logic [XLEN-1:0] b,
    input  logic            cin,
    output logic [XLEN-1:0] sum

);

    localparam int LEVELS = $clog2(XLEN);

    if (KIND == 0) begin : plain

        assign sum = a + b + XLEN'(cin);

    end

    else begin : prefix

        logic [XLEN-1:0]            p0;
        logic [(LEVELS+1)*XLEN-1:0] g, p; // level d's bit i at d * XLEN + i

        // bit 0's generate takes the carry-in, so g[i] is the carry out of bit i
        assign p0          = a ^ b;
        assign g[XLEN-1:0] = {a[XLEN-1:1] & b[XLEN-1:1], (a[0] & b[0]) | (p0[0] & cin)};
        assign p[XLEN-1:0] = p0;

        for (genvar d = 0; d < LEVELS; d++) begin : level

            for (genvar i = 0; i < XLEN; i++) begin : bit_i

                localparam int J       = (KIND == 1) ? i - (1 << d) : ((i >> d) << d) - 1;
                localparam bit COMBINE = (KIND == 1) ? (i >= (1 << d)) : (((i >> d) & 1) == 1);

                if (COMBINE) begin : combine

                    assign g[(d+1)*XLEN+i] = g[d*XLEN+i] | (p[d*XLEN+i] & g[d*XLEN+J]);
                    assign p[(d+1)*XLEN+i] = p[d*XLEN+i] & p[d*XLEN+J];

                end

                else begin : pass

                    assign g[(d+1)*XLEN+i] = g[d*XLEN+i];
                    assign p[(d+1)*XLEN+i] = p[d*XLEN+i];

                end

            end

        end

        assign sum = p0 ^ {g[LEVELS*XLEN+XLEN-2:LEVELS*XLEN], cin};

    end

endmodule // prefix_adder
