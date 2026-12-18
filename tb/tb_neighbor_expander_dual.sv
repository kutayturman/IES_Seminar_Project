
`timescale 1ns/1ps

module tb_neighbor_expander_dual;

    localparam int NUM_VERTICES  = 1440;
    localparam int MAX_DEGREE   = 11;
    localparam string ADJ_FILE    = "adjacency1440.mem";
    localparam string DEGREE_FILE = "degree1440.mem";
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1);
    localparam int SLOT_BITS = $clog2(MAX_DEGREE + 1);
    parameter int NUM_LANES = 2;

    localparam int NUM_ADJ_SLOTS = NUM_VERTICES * MAX_DEGREE;

    logic clk = 0;
    logic rst_n = 0;
    logic start = 0;
    logic [VERTEX_BITS-1:0] vertex_in;
    logic [NUM_LANES-1:0]neighbor_ready;
    logic [NUM_LANES-1:0] neighbor_valid;
    logic busy;
    logic done;
    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] neighbor_out;

    logic [VERTEX_BITS-1:0] expected_adj [0:NUM_ADJ_SLOTS-1];
    logic [DEGREE_W-1:0] expected_deg [0:NUM_VERTICES-1];
    
    int expected_slot [NUM_LANES];
    int cycles;

    // 100 MHz clock
    always #5 clk = ~clk;
    int s = 0;
    
    neighbor_expander_dual dut(
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .vertex_in(vertex_in),
        .neighbor_ready(neighbor_ready),
        .neighbor_valid(neighbor_valid),
        .busy(busy),
        .done(done),
        .neighbor_out(neighbor_out)
    );

initial begin
    $readmemh("adjacency1440.mem", expected_adj);
    $readmemh("degree1440.mem", expected_deg);

    repeat (2) @(negedge clk);
    rst_n = 1;
    #1;

    for (int i=0; i < NUM_LANES; i++)
        neighbor_ready[i] = 1;

    for (int v = 0; v < NUM_VERTICES; v++) begin
        s = 0;
        cycles = 0;

        for (int i = 0; i < NUM_LANES; i++)
            expected_slot[i] = i;

        @(negedge clk);
        vertex_in = VERTEX_BITS'(v);
        start = 1'b1;

        @(negedge clk);
        start = 1'b0;

        do begin
            for (int i = 0; i < NUM_LANES; i++)
                neighbor_ready[i] = $urandom_range(0, 1);

            @(posedge clk);

            cycles++;
            if (cycles > 1000)
                $fatal(1, "Timeout: vertex=%0d", v);

            for (int i = 0; i < NUM_LANES; i++) begin
                if (neighbor_valid[i]) begin
                    if (expected_slot[i] >= expected_deg[v])
                        $fatal(1, "Too many neighbors: vertex=%0d lane=%0d", v, i);

                    if (neighbor_out[i] !== expected_adj[v * MAX_DEGREE + expected_slot[i]])
                        $fatal(1, "Mismatch: vertex=%0d slot=%0d lane=%0d",
                               v, expected_slot[i], i);

                    if (neighbor_ready[i]) begin
                        expected_slot[i] += NUM_LANES;
                        s++;
                    end
                end
            end

            if (!done)
                @(negedge clk);

        end while (!done);

        if (s != expected_deg[v])
            $fatal(1,
                "Wrong neighbor count: vertex=%0d expected=%0d got=%0d",
                v, expected_deg[v], s);
    end

    $display("ALL TESTS PASSED");
    $finish;
end

endmodule
