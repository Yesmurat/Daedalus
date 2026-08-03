module regfile (

    input  logic        clk,
    input  logic        we3,
    input  logic        clr,
    input  logic [4:0]  a1,
    input  logic [4:0]  a2,
    input  logic [4:0]  a3,
    input  logic [31:0] wd3,
    output logic [31:0] rd1,
    output logic [31:0] rd2

);

    logic [31:0] rf[31:0];

    always_ff @(posedge clk or posedge clr) begin

        if (clr) begin

            integer i;
            for (i = 0; i < 32; i = i + 1)
                rf[i] <= 32'b0;

        end else if (we3 && (a3 != 0)) rf[a3] <= wd3;

    end

    // The register file is write-first and read occurs after write.
    // x0 must win over the write-first bypass: an instruction writing x0
    // (e.g. any `jal`/`jalr` with rd=x0, such as `j`/`ret`) is common enough
    // that a same-cycle read of x0 (e.g. any `li`, which reads x0 as rs1)
    // would otherwise see that garbage write value instead of zero.
    always_comb begin

        // port 1
        if (a1 == 0) rd1 = 32'b0;               // x0 is hardwired to zero
        else if (we3 && (a3 == a1)) rd1 = wd3;  // just-written data
        else rd1 = rf[a1];                      // stored data

        // port 2
        if (a2 == 0) rd2 = 32'b0;
        else if (we3 && (a3 == a2)) rd2 = wd3;
        else rd2 = rf[a2];

    end

endmodule // Register file
