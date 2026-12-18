
`timescale 1ns/1ps

module tb_adjacency_degree_rom_dual;

    localparam int NUM_VERTICES = 1440;
    localparam int MAX_DEGREE = 11;
    localparam int NUM_ADJ_SLOTS = NUM_VERTICES * MAX_DEGREE;

    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int SLOT_BITS = $clog2(MAX_DEGREE);
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1);
    localparam int NUM_LANES = 2;

    logic clk = 0;

    logic [VERTEX_BITS-1:0] vertex_in;
    logic [NUM_LANES-1:0][SLOT_BITS-1:0] slot_in;
    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] neighbor_out;
    logic [DEGREE_W-1:0] degree_out;

    logic [VERTEX_BITS-1:0] expected_adj [0:NUM_ADJ_SLOTS-1];
    logic [DEGREE_W-1:0] expected_deg [0:NUM_VERTICES-1];

    // 100 MHz clock
    always #5 clk = ~clk;
    
    adjacency_degree_rom_dual dut(
        .clk(clk),
        .vertex_in(vertex_in),
        .slot_in(slot_in),
        .neighbor_out(neighbor_out),
        .degree_out(degree_out)
    );

initial begin
    $readmemh("adjacency1440.mem", expected_adj);
    $readmemh("degree1440.mem", expected_deg);

    for (int v = 0; v < NUM_VERTICES; v++) begin
        for (int s = 0; s < MAX_DEGREE-1; s++) begin

            @(negedge clk);
            vertex_in = VERTEX_BITS'(v);
            slot_in[0] = SLOT_BITS'(s);
            slot_in[1] = SLOT_BITS'(s+1);

            @(posedge clk);
            #1;

            if (neighbor_out[0] !== expected_adj[v*MAX_DEGREE+s])
                $fatal(1, "Neighbor mismatch: vertex=%0d slot=%0d", v, s);

            if (neighbor_out[1] !== expected_adj[v*MAX_DEGREE+(s+1)])
                $fatal(1, "Neighbor mismatch: vertex=%0d slot=%0d", v, s+1);

            if (degree_out !== expected_deg[v])
                $fatal(1, "Degree mismatch: vertex=%0d", v);
        end
    end

    $display("ALL TESTS PASSED");
    $finish;
end

endmodule
