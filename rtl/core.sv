// The core: the pipeline (riscv.sv) with its L1 caches (cache/l1.sv), and
// the uncached path to the peripherals.
//
// Outside it are main memory, on the bus the two caches share (m_*, see
// cache/README.md), and the peripherals (soc/soc_io.sv), which take the
// data access in EX themselves (io_*) and answer a load in MEM. Accesses to
// 0x4000_0000 and up to 0x4FFF_FFFF are the peripherals': they bypass the
// data cache.
module core #(

    parameter [31:0] RESET_VECTOR = 32'h80000000,
    parameter int    ICACHE_BYTES = 4096,
    parameter int    DCACHE_BYTES = 4096,
    parameter int    LINE_BYTES   = 16,
    parameter bit    WRITE_BACK   = 1'b1, // data cache policy; else write-through
    parameter int    WB_DEPTH     = 4,    //   with this write buffer
    parameter int    ICACHE_WAYS  = 4,    // 1, 2 or 4
    parameter int    DCACHE_WAYS  = 2

) (

    input  logic        clk,
    input  logic        rst,

    // main memory
    output logic        m_req_valid,
    input  logic        m_req_ready,
    output logic        m_req_write,
    output logic        m_req_line,
    output logic        m_req_inst,
    output logic [31:0] m_req_addr,
    output logic [31:0] m_req_wdata,
    output logic [3:0]  m_req_be,
    input  logic        m_resp_valid,
    input  logic [31:0] m_resp_data,

    // the peripherals: the data access in EX, taken when io_take is high,
    // and for the access in MEM whether it was theirs and their answer
    output logic        io_take,
    output logic        io_write,
    output logic [31:0] io_addr,
    output logic [31:0] io_wdata,
    input  logic        io_sel_q,
    input  logic [31:0] io_rd,

    // interrupts and the machine timer, from the peripherals
    input  logic        irq_software,
    input  logic        irq_timer,
    input  logic        irq_external,
    input  logic [63:0] mtime,

    // observation ports, for testbenches (riscv.sv)
    output logic [31:0] PCF,
    output logic [31:0] ALUResultM,
    output logic [31:0] WriteDataM,
    output logic        MemWriteM,
    output logic [3:0]  byteEnable,
    output logic        RegWriteW,
    output logic [4:0]  RdW,
    output logic [31:0] ResultW,
    output logic [31:0] PCPlus4W

);

    logic [31:0] IMemAddr, RD_instr, DMemAddrE, DMemWDataE, RD_data, cache_rd;
    logic        IMemStall, DMemStall, DMemReadE, DMemWriteE, io_e;
    logic [3:0]  DMemBEE;

    riscv #(.RESET_VECTOR(RESET_VECTOR)) cpu (

        .clk          ( clk          ),
        .clr          ( rst          ),
        .RD_instr     ( RD_instr     ),
        .RD_data      ( RD_data      ),
        .IMemStall    ( IMemStall    ),
        .DMemStall    ( DMemStall    ),
        .irq_software ( irq_software ),
        .irq_timer    ( irq_timer    ),
        .irq_external ( irq_external ),
        .mtime        ( mtime        ),
        .IMemAddr     ( IMemAddr     ),
        .DMemAddrE    ( DMemAddrE    ),
        .DMemReadE    ( DMemReadE    ),
        .DMemWriteE   ( DMemWriteE   ),
        .DMemWDataE   ( DMemWDataE   ),
        .DMemBEE      ( DMemBEE      ),
        .PCF          ( PCF          ),
        .ALUResultM   ( ALUResultM   ),
        .WriteDataM   ( WriteDataM   ),
        .MemWriteM    ( MemWriteM    ),
        .byteEnable   ( byteEnable   ),
        .RegWriteW    ( RegWriteW    ),
        .RdW          ( RdW          ),
        .ResultW      ( ResultW      ),
        .PCPlus4W     ( PCPlus4W     )

    );

    // The access in EX is a peripheral's: keep it out of the data cache
    assign io_e = DMemAddrE[31:28] == 4'h4;

    l1 #(

        .ICACHE_BYTES ( ICACHE_BYTES ),
        .DCACHE_BYTES ( DCACHE_BYTES ),
        .LINE_BYTES   ( LINE_BYTES   ),
        .WRITE_BACK   ( WRITE_BACK   ),
        .WB_DEPTH     ( WB_DEPTH     ),
        .ICACHE_WAYS  ( ICACHE_WAYS  ),
        .DCACHE_WAYS  ( DCACHE_WAYS  )

    ) mem (

        .clk          ( clk                ),
        .rst          ( rst                ),
        .IMemAddr     ( IMemAddr           ),
        .RD_instr     ( RD_instr           ),
        .IMemStall    ( IMemStall          ),
        .DMemReadE    ( DMemReadE  & ~io_e ),
        .DMemWriteE   ( DMemWriteE & ~io_e ),
        .DMemAddrE    ( DMemAddrE          ),
        .DMemWDataE   ( DMemWDataE         ),
        .DMemBEE      ( DMemBEE            ),
        .RD_data      ( cache_rd           ),
        .DMemStall    ( DMemStall          ),
        .m_req_valid  ( m_req_valid        ),
        .m_req_ready  ( m_req_ready        ),
        .m_req_write  ( m_req_write        ),
        .m_req_line   ( m_req_line         ),
        .m_req_inst   ( m_req_inst         ),
        .m_req_addr   ( m_req_addr         ),
        .m_req_wdata  ( m_req_wdata        ),
        .m_req_be     ( m_req_be           ),
        .m_resp_valid ( m_resp_valid       ),
        .m_resp_data  ( m_resp_data        )

    );

    // The peripherals see every access; they take it when the pipeline
    // moves on, as a cache would
    assign io_take  = ~DMemStall;
    assign io_write = DMemWriteE;
    assign io_addr  = DMemAddrE;
    assign io_wdata = DMemWDataE;

    assign RD_data = io_sel_q ? io_rd : cache_rd;

endmodule // core
