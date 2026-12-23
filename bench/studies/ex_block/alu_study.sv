/*
rtl/common/alu.sv with one shared adder for add, sub and the compares (a
study's: bench/studies/ex_block), of the shape prefix_adder's KIND gives. The
same operations and W forms.
*/
module alu_study #(parameter int XLEN = 64, parameter int KIND = 0) (

    input  logic [XLEN-1:0] d0,
    input  logic [XLEN-1:0] d1,
    input  logic [3:0]      s,
    input  logic            word,
    output logic [XLEN-1:0] y

);

    localparam int SHW = $clog2(XLEN);

    logic [XLEN-1:0] a, r, b, sum;
    logic [SHW-1:0]  shamt;
    logic            sub, lt, ltu;

    assign a     = !word        ? d0 :
                   s == 4'b1001 ? XLEN'($signed(d0[31:0])) : XLEN'(d0[31:0]);
    assign shamt = {d1[SHW-1] & ~word, d1[SHW-2:0]};
    assign y     = word ? XLEN'($signed(r[31:0])) : r;

    assign sub = s == 4'b0001 || s == 4'b0101 || s == 4'b0110;
    assign b   = sub ? ~d1 : d1;

    prefix_adder #(.XLEN(XLEN), .KIND(KIND)) add (

        .a   ( a   ),
        .b   ( b   ),
        .cin ( sub ),
        .sum ( sum )

    );

    // a - b's sign, unless the operands' differ
    assign lt  = (a[XLEN-1] == d1[XLEN-1]) ? sum[XLEN-1] : a[XLEN-1];
    assign ltu = (a[XLEN-1] == d1[XLEN-1]) ? sum[XLEN-1] : d1[XLEN-1];

    always_comb begin

        case (s)

            4'b0000, 4'b0001: r = sum;
            4'b0111:          r = a << shamt;
            4'b0101:          r = XLEN'(lt);
            4'b0110:          r = XLEN'(ltu);
            4'b0100:          r = a ^ d1;
            4'b1001:          r = $signed(a) >>> shamt;
            4'b1000:          r = a >> shamt;
            4'b0011:          r = a | d1;
            4'b0010:          r = a & d1;

            default:          r = '0;

        endcase

    end

endmodule // alu_study
