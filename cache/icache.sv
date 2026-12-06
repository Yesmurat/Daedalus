// Instruction cache: direct-mapped, BYTES in lines of LINE_BYTES.
//
// It sits where the instruction memory was and keeps its timing: the core
// gives the next fetch address (IMemAddr) a cycle ahead, and the data,
// tag and valid arrays are all read with it, synchronously, so they can be
// block RAM or SRAM. The next cycle compares the tag against that address,
// now the core's PCF: a hit is the instruction, a miss raises stall
// (IMemStall) and fetches the line from memory.
//
// While it stalls, the core keeps giving the same address - or a new one,
// when a mispredict redirects fetch; a line fill already started still
// completes, and the next lookup is then for the new address.
//
// The arrays are written by a fill while they're read; a read in the cycle
// of a write sees the old contents, so a fill is followed by one cycle in
// which nothing is decided (SETTLE) before the address is looked up again.
module icache #(

    parameter int BYTES      = 4096,
    parameter int LINE_BYTES = 16

) (

    input  logic        clk,
    input  logic        rst,

    // core
    input  logic [31:0] addr,   // IMemAddr
    output logic [31:0] rdata,  // RD_instr
    output logic        stall,  // IMemStall

    // memory bus: line reads
    output logic        req_valid,
    input  logic        req_ready,
    output logic [31:0] req_addr,
    input  logic        resp_valid,
    input  logic [31:0] resp_data

);

    localparam int LINE_WORDS = LINE_BYTES / 4;
    localparam int SETS       = BYTES / LINE_BYTES;
    localparam int OFF        = $clog2(LINE_BYTES); // byte-offset bits
    localparam int IDX        = $clog2(SETS);       // index bits
    localparam int WOFF       = OFF - 2;            // word-offset bits
    localparam int TAGW       = 32 - OFF - IDX;

    // The arrays
    logic [31:0]     data_ram [SETS*LINE_WORDS];
    logic [TAGW-1:0] tag_ram  [SETS];
    logic [SETS-1:0] valid;

    // Lookup: the arrays read at the address the core gives, compared the
    // next cycle
    logic [31:0]     a_q;
    logic [TAGW-1:0] tag_q;
    logic            valid_q, hit;

    always_ff @(posedge clk) begin
        a_q     <= addr;
        rdata   <= data_ram[addr[OFF+IDX-1:2]];
        tag_q   <= tag_ram[addr[OFF+IDX-1:OFF]];
        valid_q <= valid[addr[OFF+IDX-1:OFF]];
    end

    assign hit = valid_q && tag_q == a_q[31:OFF+IDX];

    // Line fills
    typedef enum logic [1:0] { LOOKUP, FILL, SETTLE } state_t;
    state_t state;

    logic [31-OFF:0] fill_line; // line address being filled
    logic [WOFF-1:0] beat;

    assign stall     = state != LOOKUP || !hit;
    assign req_valid = state == LOOKUP && !hit && !rst;
    assign req_addr  = {a_q[31:OFF], {OFF{1'b0}}};

    always_ff @(posedge clk) begin

        if (rst) begin

            state <= LOOKUP;
            valid <= '0;

        end else begin

            case (state)

                LOOKUP: if (req_valid && req_ready) begin
                    fill_line <= a_q[31:OFF];
                    beat      <= '0;
                    state     <= FILL;
                end

                FILL: if (resp_valid) begin
                    data_ram[{fill_line[IDX-1:0], beat}] <= resp_data;
                    beat <= beat + 1'b1;
                    if (beat == WOFF'(LINE_WORDS - 1)) begin
                        tag_ram[fill_line[IDX-1:0]] <= fill_line[31-OFF:IDX];
                        valid[fill_line[IDX-1:0]]   <= 1'b1;
                        state <= SETTLE;
                    end
                end

                default: state <= LOOKUP; // SETTLE

            endcase

        end

    end

endmodule // icache
