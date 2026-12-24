/*
Whether a CSR instruction is illegal: no such CSR, or a write to a read-only
one. Decided in ID from the instruction alone, so that MEM's trap and redirect
don't wait for it. A CSR listed here also needs its read in csr.sv.
*/
module csr_check (

    input  logic [11:0] addr,
    input  logic [1:0]  op,       // funct3[1:0]
    input  logic        src_zero, // rs1 / zimm is 0
    output logic        illegal

);

    logic exists;

    always_comb begin

        case (addr)
            12'h300, 12'h301, 12'h304, 12'h305,
            12'h340, 12'h341, 12'h342, 12'h343, 12'h344,
            12'hB00, 12'hB02, 12'hC00, 12'hC01, 12'hC02,
            12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15: exists = 1'b1;
            default: // mhpmcounter3-31, mhpmevent3-31: zero
                exists = (addr[11:5] == 7'b1011000 || addr[11:5] == 7'b0011001) && addr[4:0] >= 5'd3;
        endcase

    end

    assign illegal = !exists || (addr[11:10] == 2'b11 && (op == 2'b01 || !src_zero));

endmodule // csr_check
