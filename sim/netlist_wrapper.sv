// Stands in for rtl/riscv.sv when simulating the synthesized netlist
// (`make synth-test`). Yosys flattens parameters away, so the netlist module
// (renamed riscv_netlist by synth/Makefile) has no RESET_VECTOR for
// rtl/top.sv to override; this wrapper accepts it with riscv's own port list
// and forwards everything else straight through.
//
// The netlist is synthesized at rtl/riscv.sv's default RESET_VECTOR, at one
// XLEN. Any other reset vector can't take effect, so it's rejected at
// elaboration instead of silently ignored - keep NETLIST_RESET_VECTOR in step
// with that default. A netlist of another XLEN fails on its port widths.
module riscv #(

    parameter int        XLEN         = 64,
    parameter [XLEN-1:0] RESET_VECTOR = XLEN'(32'h80000000)

) (

    input  logic              clk,
    input  logic              clr,
    input  logic [31:0]       RD_instr,
    input  logic [XLEN-1:0]   RD_data,
    input  logic              DMemFault,
    input  logic              IMemFault,
    input  logic              IMemStall,
    input  logic              DMemStall,
    input  logic              irq_software,
    input  logic              irq_timer,
    input  logic              irq_external,
    input  logic [63:0]       mtime,
    output logic [XLEN-1:0]   IMemAddr,
    output logic [XLEN-1:0]   DMemAddrE,
    output logic              DMemReadE,
    output logic              DMemFenceIE,
    output logic              DMemWriteE,
    output logic [XLEN-1:0]   DMemWDataE,
    output logic [XLEN/8-1:0] DMemBEE,
    output logic [XLEN-1:0]   PCF,
    output logic [XLEN-1:0]   ALUResultM,
    output logic [XLEN-1:0]   WriteDataM,
    output logic              MemWriteM,
    output logic [XLEN/8-1:0] byteEnable,
    output logic              RegWriteW,
    output logic [4:0]        RdW,
    output logic [XLEN-1:0]   ResultW,
    output logic [XLEN-1:0]   PCPlus4W

);

    localparam [XLEN-1:0] NETLIST_RESET_VECTOR = XLEN'(32'h80000000);

    if (RESET_VECTOR != NETLIST_RESET_VECTOR) begin : g_reset_vector_check
        $error("netlist was synthesized with RESET_VECTOR=%h, got %h",
               NETLIST_RESET_VECTOR, RESET_VECTOR);
    end

    riscv_netlist netlist (.*);

endmodule // riscv
