// A store's value (in its low bits), copied to every byte lane its enables
// could pick
module store_lanes #(parameter int XLEN = 64) (

    input  logic [XLEN-1:0]   wdata,
    input  logic [XLEN/8-1:0] be,
    output logic [XLEN-1:0]   lanes

);

    always_comb begin

        case (be)
            8'h01, 8'h02, 8'h04, 8'h08, 8'h10, 8'h20, 8'h40, 8'h80:
                lanes = {8{wdata[7:0]}};
            8'h03, 8'h0c, 8'h30, 8'hc0:
                lanes = {4{wdata[15:0]}};
            8'h0f, 8'hf0:
                lanes = {2{wdata[31:0]}};
            default:
                lanes = wdata;
        endcase

    end

endmodule // store_lanes
