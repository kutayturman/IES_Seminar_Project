`timescale 1ns/1ps

module tb_fpga_top;
    localparam int NUM_VERTICES = 1440;
    localparam int NUM_SEEDS = 9;
    localparam int MAX_DEGREE = 11;
    localparam int EXPECTED_CYCLES = 11924;
    localparam logic [63:0] INFINITY = 64'h7FFFFFFFFFFFFFFF;
    localparam logic [10:0] NO_PARENT = 11'h7ff;

    logic clk = 1'b0;
    always #5.263 clk = ~clk;

    // Ignore clock wizard and vio. Drive the controls directly.
    fpga_top #(.SIMULATION(1'b1)) uut (.clk_12mhz(clk));

    logic [63:0] expected_distance [0:NUM_VERTICES-1];
    logic [63:0] expected_weight [0:NUM_VERTICES-1];
    logic [1:0] expected_id [0:NUM_VERTICES-1];
    logic expected_eligible [0:NUM_VERTICES-1];
    logic [10:0] seeds [0:NUM_SEEDS-1];
    logic [10:0] adjacency [0:NUM_VERTICES*MAX_DEGREE-1];
    logic [3:0] degree [0:NUM_VERTICES-1];

    int weight_writes = 0, seed_writes = 0;

    always @(posedge clk) begin
        if (uut.rst_n && uut.weight_write_en) begin
            if (weight_writes >= NUM_VERTICES)
                $fatal(1, "Too many weight writes");
            if (uut.load_addr !== 11'(weight_writes) ||
                uut.weight_value !== expected_weight[weight_writes] ||
                uut.weight_id !== expected_id[weight_writes] ||
                uut.can_enter !== expected_eligible[weight_writes])
                $fatal(1, "Incorrect weight entry %0d", weight_writes);
            weight_writes++;
        end
        if (uut.rst_n && uut.seed_write_en) begin
            if (seed_writes >= NUM_SEEDS)
                $fatal(1, "Too many seed writes");
            if (uut.load_addr !== 11'(seed_writes) ||
                uut.seed_vertex !== seeds[seed_writes])
                $fatal(1, "Incorrect seed %0d", seed_writes);
            seed_writes++;
        end
    end

    function automatic bit is_seed(input int vertex);
        for (int s = 0; s < NUM_SEEDS; s++)
            if (seeds[s] == vertex) return 1'b1;
        return 1'b0;
    endfunction

    function automatic bit has_edge(input int from_vertex, input int to_vertex);
        for (int s = 0; s < int'(degree[from_vertex]); s++)
            if (adjacency[from_vertex*MAX_DEGREE+s] == to_vertex)
                return 1'b1;
        return 1'b0;
    endfunction

    task automatic run_trace(input int run_number);
        int p;
        @(negedge clk);
        if (!uut.ready) $fatal(1, "Top is not ready");
        uut.vio_start = 1'b1;
        @(negedge clk);
        uut.vio_start = 1'b0;

        wait (uut.done_latched === 1'b1);
        @(negedge clk);
        if (uut.completed_cycles !== 32'(EXPECTED_CYCLES))
            $fatal(1, "Run %0d: expected %0d cycles, got %0d",
                   run_number, EXPECTED_CYCLES, uut.completed_cycles);

        // Lane 0 provides RAM readback while the core is idle.
        for (int v = 0; v < NUM_VERTICES; v++) begin
            uut.vio_read_vertex = 11'(v);
            repeat (2) @(negedge clk);
            if (uut.vertex_distance[0] !== expected_distance[v])
                $fatal(1, "Vertex %0d: expected %h, got %h",
                       v, expected_distance[v], uut.vertex_distance[0]);

            if (expected_distance[v] == INFINITY) begin
                if (uut.vertex_discovered[0] !== 1'b0 ||
                    uut.vertex_parent[0] !== NO_PARENT)
                    $fatal(1, "Invalid unreachable vertex %0d", v);
            end else begin
                if (uut.vertex_discovered[0] !== 1'b1)
                    $fatal(1, "Vertex %0d should be discovered", v);
                if (is_seed(v)) begin
                    if (uut.vertex_parent[0] !== NO_PARENT)
                        $fatal(1, "Seed %0d should have no parent", v);
                end else begin
                    p = int'(uut.vertex_parent[0]);
                    if ($isunknown(uut.vertex_parent[0]) || p >= NUM_VERTICES)
                        $fatal(1, "Invalid parent for vertex %0d", v);
                    if (!has_edge(p, v) || expected_distance[p] >= INFINITY ||
                        expected_distance[p] + expected_weight[v] != expected_distance[v])
                        $fatal(1, "Parent not on a shortest path for vertex %0d", v);
                end
            end
        end

        // This check is a bit redundant, but it ensures that the cycle 
        // count is stable during readback. AI recommended it and I liked it.
        if (uut.completed_cycles !== 32'(EXPECTED_CYCLES))
            $fatal(1, "Cycle count changed during readback");
        $display("PASS: run %0d, %0d cycles, all %0d vertices checked",
                 run_number, uut.completed_cycles, NUM_VERTICES);
    endtask

    initial begin
        uut.vio_reset = 1'b1;
        uut.vio_start = 1'b0;
        uut.vio_read_vertex = '0;

        $readmemh("trace_expected.mem", expected_distance);
        $readmemh("trace_weights.mem", expected_weight);
        $readmemh("trace_weight_ids.mem", expected_id);
        $readmemh("trace_eligibility.mem", expected_eligible);
        $readmemh("trace_seeds.mem", seeds);
        $readmemh("trace_adjacency.mem", adjacency);
        $readmemh("trace_degree.mem", degree);

        repeat (2) @(negedge clk);
        uut.vio_reset = 1'b0;
        wait (uut.ready === 1'b1);
        @(negedge clk);

        run_trace(1);
        run_trace(2);
        if (weight_writes != NUM_VERTICES || seed_writes != NUM_SEEDS)
            $fatal(1, "Unexpected reload between searches");

        $display("PASS: all tests completed successfully");
        $finish;
    end

    initial begin
        #2ms;
        $fatal(1, "Simulation timed out");
    end
endmodule
