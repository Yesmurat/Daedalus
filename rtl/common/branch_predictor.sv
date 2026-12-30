/*
Branch prediction at fetch: jal is taken; a branch is taken if backward, not
if forward, unless its 2-bit counter disagrees (counter_table.sv); a return is
predicted from the return-address stack (ras.sv). Other jalr aren't predicted.
What the counters and the stack hold never changes results: EX checks the
target.
*/
module branch_predictor #(

    parameter int        XLEN         = 64,
    parameter int        ENTRIES      = 128,     // counters; a power of two
    parameter int        RAS_DEPTH    = 4,       // a power of two, at least 2
    parameter [XLEN-1:0] RESET_VECTOR = '0       // the stack's contents at reset

) (

    input  logic                         clk,
    input  logic                         rst,

    // Fetch
    input  logic [XLEN-1:0]              fetch_addr, // the PC fetch moves to next cycle
    input  logic [31:0]                  instr,      // the instruction at pc
    input  logic [XLEN-1:0]              pc,
    output logic                         taken,      // predicted taken: fetch target next
    output logic [XLEN-1:0]              target,
    output logic [1:0]                   counter,    // this branch's counter, for the update

    // The return-address stack
    input  logic                         advance,     // the instruction at pc goes on to ID
    input  logic [XLEN-1:0]              pc_plus4,    // what a call there pushes
    output logic [$clog2(RAS_DEPTH)-1:0] ras_ptr,     // the pointer after it
    input  logic                         restore,     // a redirect from MEM:
    input  logic [$clog2(RAS_DEPTH)-1:0] restore_ptr, // back to its pointer

    // Update, from a conditional branch resolved in EX
    input  logic                         update,          // a branch on the right path is in EX
    input  logic [XLEN-1:0]              update_pc,
    input  logic                         update_backward, // its offset is negative
    input  logic                         update_taken,    // its outcome
    input  logic [1:0]                   update_counter   // its counter as read at fetch

);

    logic            is_branch, is_jal;
    logic [XLEN-1:0] imm_b, imm_j, target_b, target_j;

    assign is_branch = (instr[6:0] == 7'b1100011);
    assign is_jal    = (instr[6:0] == 7'b1101111);

    // B-type and J-type immediates; a negative one means a backward branch.
    assign imm_b = {{(XLEN-12){instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};
    assign imm_j = {{(XLEN-20){instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0};

    // Both targets are added at once and the decode picks one at the end, off
    // fetch's longest path (instruction in, next fetch address out)
    assign target_b = pc + imm_b;
    assign target_j = pc + imm_j;

    logic            is_return;
    logic [XLEN-1:0] ras_target;

    counter_table #(.XLEN(XLEN), .ENTRIES(ENTRIES)) counters (

        .clk             ( clk             ),
        .fetch_addr      ( fetch_addr      ),
        .counter         ( counter         ),
        .update          ( update          ),
        .update_pc       ( update_pc       ),
        .update_backward ( update_backward ),
        .update_taken    ( update_taken    ),
        .update_counter  ( update_counter  )

    );

    ras #(.XLEN(XLEN), .DEPTH(RAS_DEPTH), .RESET_VECTOR(RESET_VECTOR)) return_stack (

        .clk         ( clk         ),
        .rst         ( rst         ),
        .instr       ( instr       ),
        .pc_plus4    ( pc_plus4    ),
        .advance     ( advance     ),
        .is_return   ( is_return   ),
        .target      ( ras_target  ),
        .ptr         ( ras_ptr     ),
        .restore     ( restore     ),
        .restore_ptr ( restore_ptr )

    );

    assign taken = is_jal | is_return | (is_branch & (instr[31] ^ counter[1]));
    // AND-OR, not a mux: synthesis would merge the two adders into one, with
    // the decode in front of it
    assign target = ({XLEN{is_return}}           & ras_target) |
                    ({XLEN{is_jal}}              & target_j)   |
                    ({XLEN{!is_return && !is_jal}} & target_b);

endmodule // branch_predictor
