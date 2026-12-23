/*
EX's loop alone, for timing in SKY130 (bench/studies/ex_block): the ID/EX
registers, forwarding from NF sources (the EX/MEM result, then NF-1 later
ones), the operand muxes, the ALU, the branch compare and the address adder,
into the EX/MEM registers. The result register feeds the forwarding back, as
in rtl/datapath.sv. ALUKIND 0 is rtl/common/alu.sv, 1 to 3 alu_study with a
prefix_adder of KIND 0 to 2. MULDIV adds rtl/common's multiplier and
divider on the forwarded operands, as in the datapath: loads on the nets the
ALU's path starts with.

A pin a bit wide would crowd the die, so ID/EX is a shift register fed by
one pin, and one pin carries the parity of everything EX/MEM holds. The
paths between the registers are the pipeline's.
*/
module ex_block #(

    parameter int XLEN    = 64,
    parameter int NF      = 4,
    parameter int ALUKIND = 0,
    parameter int MULDIV  = 0

) (

    input  logic clk,
    input  logic din,
    output logic dout

);

    // ID/EX, one shift register
    localparam int W = (NF + 3) * XLEN + 2 * NF + 13;

    logic [W-1:0]           idex;
    logic [XLEN-1:0]        rd1, rd2, imm, pc;
    logic [(NF-1)*XLEN-1:0] late;       // the later stages' results
    logic [NF-1:0]          fwa, fwb;   // forwarding selects
    logic                   srca_rf, alusrc_imm, word;
    logic [3:0]             ctl;
    logic [2:0]             funct3;
    logic                   mstart, dstart, drst;

    // EX/MEM
    logic [XLEN-1:0] result_m, addr_m, wdata_m;
    logic            taken_m, busy_m;

    always_ff @(posedge clk) begin

        idex <= {idex[W-2:0], din};

    end

    assign {rd1, rd2, imm, pc, late, fwa, fwb, srca_rf, alusrc_imm, word, ctl, funct3, mstart, dstart, drst} = idex;

    function automatic logic [XLEN-1:0] forward(input logic [NF-1:0] sel, input logic [XLEN-1:0] rf);

        forward = {XLEN{sel[0]}} & rf | {XLEN{sel[1]}} & result_m;

        for (int i = 0; i < NF - 2; i++) begin
            forward = forward | ({XLEN{sel[i+2]}} & late[i*XLEN +: XLEN]);
        end

    endfunction

    logic [XLEN-1:0] srca1, wdata, srca, srcb, alu_y, addr;
    logic            taken;

    assign srca1 = forward(fwa, rd1);
    assign wdata = forward(fwb, rd2);
    assign srca  = srca_rf ? srca1 : pc;
    assign srcb  = alusrc_imm ? imm : wdata;
    assign addr  = srca1 + imm;

    if (ALUKIND == 0) begin : rtl_alu

        alu #(.XLEN(XLEN)) alu (

            .d0   ( srca  ),
            .d1   ( srcb  ),
            .s    ( ctl   ),
            .word ( word  ),
            .y    ( alu_y )

        );

    end

    else begin : study_alu

        alu_study #(.XLEN(XLEN), .KIND(ALUKIND - 1)) alu (

            .d0   ( srca  ),
            .d1   ( srcb  ),
            .s    ( ctl   ),
            .word ( word  ),
            .y    ( alu_y )

        );

    end

    branch_unit #(.XLEN(XLEN)) bu (

        .SrcAE        ( srca   ),
        .SrcBE        ( srcb   ),
        .funct3E      ( funct3 ),
        .branchTakenE ( taken  )

    );

    logic [XLEN-1:0] mul_r, div_r;

    if (MULDIV != 0) begin : md

        logic mul_busy, div_busy;

        multiplier #(.XLEN(XLEN)) mul (

            .clk    ( clk         ),
            .hold   ( 1'b0        ),
            .start  ( mstart      ),
            .a      ( srca1       ),
            .b      ( wdata       ),
            .op     ( funct3[1:0] ),
            .word   ( word        ),
            .busy   ( mul_busy    ),
            .result ( mul_r       )

        );

        divider #(.XLEN(XLEN)) div (

            .clk    ( clk         ),
            .rst    ( drst        ),
            .hold   ( 1'b0        ),
            .start  ( dstart      ),
            .a      ( srca1       ),
            .b      ( wdata       ),
            .op     ( funct3[1:0] ),
            .word   ( word        ),
            .busy   ( div_busy    ),
            .result ( div_r       )

        );

        always_ff @(posedge clk) begin

            busy_m <= mul_busy ^ div_busy;

        end

    end

    else begin : no_md

        assign mul_r  = '0;
        assign div_r  = '0;
        assign busy_m = 1'b0;

    end

    always_ff @(posedge clk) begin

        result_m <= alu_y;
        addr_m   <= addr;
        wdata_m  <= wdata;
        taken_m  <= taken;
        dout     <= ^{result_m, addr_m, wdata_m, taken_m, mul_r, div_r, busy_m};

    end

endmodule // ex_block
