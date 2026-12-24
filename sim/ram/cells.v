// Functional models of the standard cells generate_ram's RAMs use
// (sky130_fd_sc_hd), for simulating their netlists (sim/ram/); the
// liberty's functions. Fill and tap cells have none.
module sky130_fd_sc_hd__dfxtp_1 (input CLK, input D, output reg Q);
    always @(posedge CLK) Q <= D;
endmodule // sky130_fd_sc_hd__dfxtp_1
module sky130_fd_sc_hd__ebufn_1 (input A, input TE_B, output Z);
    assign Z = TE_B ? 1'bz : A;
endmodule // sky130_fd_sc_hd__ebufn_1
module sky130_fd_sc_hd__and2_0 (input A, input B, output X);
    assign X = A & B;
endmodule // sky130_fd_sc_hd__and2_0
module sky130_fd_sc_hd__and2_1 (input A, input B, output X);
    assign X = A & B;
endmodule // sky130_fd_sc_hd__and2_1
module sky130_fd_sc_hd__buf_1 (input A, output X);
    assign X = A;
endmodule // sky130_fd_sc_hd__buf_1
module sky130_fd_sc_hd__clkinv_1 (input A, output Y);
    assign Y = ~A;
endmodule // sky130_fd_sc_hd__clkinv_1
module sky130_fd_sc_hd__clkinv_4 (input A, output Y);
    assign Y = ~A;
endmodule // sky130_fd_sc_hd__clkinv_4
module sky130_fd_sc_hd__buf_4 (input A, output X);
    assign X = A;
endmodule // sky130_fd_sc_hd__buf_4
module sky130_fd_sc_hd__buf_8 (input A, output X);
    assign X = A;
endmodule // sky130_fd_sc_hd__buf_8
module sky130_fd_sc_hd__clkbuf_4 (input A, output X);
    assign X = A;
endmodule // sky130_fd_sc_hd__clkbuf_4
module sky130_fd_sc_hd__diode_2 (input DIODE);
endmodule // sky130_fd_sc_hd__diode_2
module sky130_fd_sc_hd__nand2_1 (input A, input B, output Y);
    assign Y = ~(A & B);
endmodule // sky130_fd_sc_hd__nand2_1
module sky130_fd_sc_hd__nor2_1 (input A, input B, output Y);
    assign Y = ~(A | B);
endmodule // sky130_fd_sc_hd__nor2_1
module sky130_fd_sc_hd__a22oi_1 (input A1, input A2, input B1, input B2, output Y);
    assign Y = ~((A1 & A2) | (B1 & B2));
endmodule // sky130_fd_sc_hd__a22oi_1
// integrated clock gate: GATE latched while CLK is low
module sky130_fd_sc_hd__dlclkp_1 (input CLK, input GATE, output GCLK);
    reg q;
    always @(*) if (!CLK) q = GATE;
    assign GCLK = CLK & q;
endmodule // sky130_fd_sc_hd__dlclkp_1
module sky130_fd_sc_hd__dlclkp_4 (input CLK, input GATE, output GCLK);
    reg q;
    always @(*) if (!CLK) q = GATE;
    assign GCLK = CLK & q;
endmodule // sky130_fd_sc_hd__dlclkp_4
module sky130_fd_sc_hd__tapvpwrvgnd_1 ();
endmodule // sky130_fd_sc_hd__tapvpwrvgnd_1
module sky130_fd_sc_hd__fill_1 ();
endmodule // sky130_fd_sc_hd__fill_1
module sky130_fd_sc_hd__fill_2 ();
endmodule // sky130_fd_sc_hd__fill_2
module sky130_fd_sc_hd__fill_4 ();
endmodule // sky130_fd_sc_hd__fill_4
module sky130_fd_sc_hd__fill_8 ();
endmodule // sky130_fd_sc_hd__fill_8
