// Load extension, in MEM: the loaded byte or halfword, sign- or zero-extended
module loadext #(parameter int XLEN = 32) (

    input  logic [2:0]      LoadTypeM, // which is funct3M propagated from funct3D from the control unit
    input  logic [XLEN-1:0] RD_data,
    input  logic [1:0]      byteAddrM,
    output logic [XLEN-1:0] load_data

);

    always_comb begin

        case (LoadTypeM)

            3'b000: case (byteAddrM) // lb

                2'b00: load_data = {{(XLEN-8){RD_data[7]}}, RD_data[7:0]};
                2'b01: load_data = {{(XLEN-8){RD_data[15]}}, RD_data[15:8]};
                2'b10: load_data = {{(XLEN-8){RD_data[23]}}, RD_data[23:16]};
                2'b11: load_data = {{(XLEN-8){RD_data[31]}}, RD_data[31:24]};

                default: load_data = '0;

            endcase

            3'b100: case (byteAddrM) // lbu

                2'b00: load_data = XLEN'(RD_data[7:0]);
                2'b01: load_data = XLEN'(RD_data[15:8]);
                2'b10: load_data = XLEN'(RD_data[23:16]);
                2'b11: load_data = XLEN'(RD_data[31:24]);

                default: load_data = '0;

            endcase

            3'b001: if (byteAddrM[1] == 1'b0) load_data = {{(XLEN-16){RD_data[15]}}, RD_data[15:0]};  // lh
                    else                      load_data = {{(XLEN-16){RD_data[31]}}, RD_data[31:16]};

            3'b101: if (byteAddrM[1] == 1'b0) load_data = XLEN'(RD_data[15:0]);  // lhu
                    else                      load_data = XLEN'(RD_data[31:16]);

            3'b010: load_data = RD_data; // lw

            default: load_data = 'x; // don't care

        endcase

    end

endmodule
