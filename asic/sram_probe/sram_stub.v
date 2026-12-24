// The macro's ports, for synthesis to treat it as a black box (its timing,
// layout and netlist come from the sky130ram platform files).
(* blackbox *)
module sky130_sram_1rw1r_128x256_8 (
    input           clk0,
    input           csb0,
    input           web0,
    input   [15:0]  wmask0,
    input   [7:0]   addr0,
    input   [127:0] din0,
    output  [127:0] dout0,
    input           clk1,
    input           csb1,
    input   [7:0]   addr1,
    output  [127:0] dout1
);
endmodule // sky130_sram_1rw1r_128x256_8
