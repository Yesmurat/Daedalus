/*
alu_study against rtl/common/alu.sv, for each adder shape, on random operands
and the corners (run with Verilator --binary; see ex_block.mk).
*/
module alu_check;

    logic [63:0] d0, d1;
    logic [3:0]  s;
    logic        word;
    logic [63:0] y_ref, y0, y1, y2;
    int          errors = 0;

    alu                   u_ref ( .d0, .d1, .s, .word, .y ( y_ref ) );
    alu_study #(.KIND(0)) u0    ( .d0, .d1, .s, .word, .y ( y0    ) );
    alu_study #(.KIND(1)) u1    ( .d0, .d1, .s, .word, .y ( y1    ) );
    alu_study #(.KIND(2)) u2    ( .d0, .d1, .s, .word, .y ( y2    ) );

    logic [3:0] ops [10] = '{4'b0000, 4'b0001, 4'b0111, 4'b0101, 4'b0110,
                             4'b0100, 4'b1001, 4'b1000, 4'b0011, 4'b0010};

    initial begin

        for (int n = 0; n < 2000000; n++) begin

            d0   = {$urandom, $urandom};
            d1   = {$urandom, $urandom};
            s    = ops[$urandom_range(9)];
            word = $urandom_range(1);

            case ($urandom_range(7))
                0:       d0 = '0;
                1:       d1 = '0;
                2:       d1 = d0;
                3:       d0 = '1;
                4:       d1 = {1'b1, 63'b0};
                5:       d0 = {1'b1, 63'b0};
                default: ;
            endcase

            #1;

            if (y_ref !== y0 || y_ref !== y1 || y_ref !== y2) begin
                errors++;
                if (errors < 5) $display("MISMATCH s=%b word=%b d0=%h d1=%h ref=%h %h %h %h",
                                         s, word, d0, d1, y_ref, y0, y1, y2);
            end

        end

        $display("%s: %0d mismatches", errors == 0 ? "PASS" : "FAIL", errors);
        $finish;

    end

endmodule // alu_check
