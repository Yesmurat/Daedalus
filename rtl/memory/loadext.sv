// Load extension, in MEM: the loaded byte, halfword or (RV64) word, sign- or
// zero-extended
module loadext #(parameter int XLEN = 32) (

    input  logic [2:0]                LoadTypeM, // which is funct3M propagated from funct3D from the control unit
    input  logic [XLEN-1:0]           RD_data,
    input  logic [$clog2(XLEN/8)-1:0] byteAddrM,
    output logic [XLEN-1:0]           load_data

);

    // The 32-bit word the access is in
    logic [31:0] word;

    if (XLEN == 64) begin : g_rv64
        assign word = byteAddrM[2] ? RD_data[XLEN-1 -: 32] : RD_data[31:0];
    end

    else begin : g_rv32
        assign word = RD_data;
    end

    logic [7:0]  b;
    logic [15:0] h;

    always_comb begin

        case (byteAddrM[1:0])

            2'b00: b = word[7:0];
            2'b01: b = word[15:8];
            2'b10: b = word[23:16];
            2'b11: b = word[31:24];

            default: b = '0;

        endcase

    end

    assign h = byteAddrM[1] ? word[31:16] : word[15:0];

    always_comb begin

        case (LoadTypeM)

            3'b000: load_data = XLEN'($signed(b)); // lb
            3'b100: load_data = XLEN'(b);          // lbu
            3'b001: load_data = XLEN'($signed(h)); // lh
            3'b101: load_data = XLEN'(h);          // lhu
            3'b010: load_data = XLEN'($signed(word)); // lw

            // RV64's own
            3'b110: load_data = XLEN == 64 ? XLEN'(word) : 'x; // lwu
            3'b011: load_data = XLEN == 64 ? RD_data     : 'x; // ld

            default: load_data = 'x; // don't care

        endcase

    end

endmodule
