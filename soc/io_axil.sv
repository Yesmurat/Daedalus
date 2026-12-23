/*
The peripherals (soc_io.sv) as an AXI4-Lite slave, one access at a time.
soc_io takes an access in one cycle and acts on it in the next (a write
lands, a read's word is out), so each is handed to it, followed by a cycle
in which it's done, then answered: OKAY, or DECERR outside its map.
*/
module io_axil #(

    parameter int XLEN     = 64,
    parameter int CLK_HZ   = 12_000_000,
    parameter int BAUD     = 115_200,
    parameter int LED_BITS = 7

) (

    input  logic                clk,
    input  logic                rst,

    // AXI4-Lite
    input  logic [XLEN-1:0]     awaddr,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [2:0]          awprot,
    input  logic [2:0]          arprot,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [XLEN/8-1:0]   wstrb,
    input  logic                awvalid,
    output logic                awready,

    input  logic [XLEN-1:0]     wdata,
    input  logic                wvalid,
    output logic                wready,

    output logic [1:0]          bresp,
    output logic                bvalid,
    input  logic                bready,

    input  logic [XLEN-1:0]     araddr,
    input  logic                arvalid,
    output logic                arready,

    output logic [XLEN-1:0]     rdata,
    output logic [1:0]          rresp,
    output logic                rvalid,
    input  logic                rready,

    output logic [LED_BITS-1:0] leds,
    output logic                uart_tx_o,

    output logic [63:0]         mtime,
    output logic                irq_timer,
    output logic                irq_software,
    output logic                irq_external

);

    typedef enum logic [1:0] { IDLE, TAKE, ACT, RESP } state_t;
    state_t state;

    logic              is_write;
    logic [XLEN-1:0]   a_q, d_q;
    logic [XLEN/8-1:0] be_q;

    // A write needs its address and data both; a read goes first
    logic start_r, start_w;
    assign start_r = state == IDLE && arvalid;
    assign start_w = state == IDLE && !arvalid && awvalid && wvalid;

    assign arready = start_r;
    assign awready = start_w;
    assign wready  = start_w;

    // soc_io: the access (TAKE), then a cycle with nothing new (ACT)
    logic            io_sel_q, io_err_q;
    logic [XLEN-1:0] io_rd;

    soc_io #(.XLEN(XLEN), .CLK_HZ(CLK_HZ), .BAUD(BAUD), .LED_BITS(LED_BITS)) io (

        .clk          ( clk                           ),
        .rst          ( rst                           ),
        .take         ( state == TAKE || state == ACT ),
        .write        ( state == TAKE && is_write     ),
        .addr         ( a_q                           ),
        .wdata        ( d_q                           ),
        .be           ( be_q                          ),
        .sel_q        ( io_sel_q                      ),
        .err_q        ( io_err_q                      ),
        .rd           ( io_rd                         ),
        .leds         ( leds                          ),
        .uart_tx_o    ( uart_tx_o                     ),
        .mtime        ( mtime                         ),
        .irq_timer    ( irq_timer                     ),
        .irq_software ( irq_software                  ),
        .irq_external ( irq_external                  )

    );

    assign bvalid = state == RESP && is_write;
    assign rvalid = state == RESP && !is_write;

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

        end

        else begin

            case (state)

                IDLE: if (start_r || start_w) begin
                    is_write <= start_w;
                    a_q      <= start_r ? araddr : awaddr;
                    d_q      <= wdata;
                    be_q     <= wstrb;
                    state    <= TAKE;
                end

                TAKE: state <= ACT;

                // done: keep the answer
                ACT: begin
                    rdata <= io_rd;
                    bresp <= io_sel_q && !io_err_q ? 2'b00 : 2'b11;
                    rresp <= io_sel_q && !io_err_q ? 2'b00 : 2'b11;
                    state <= RESP;
                end

                default: if ((bvalid && bready) || (rvalid && rready)) state <= IDLE; // RESP

            endcase

        end

    end

endmodule // io_axil
