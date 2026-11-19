`timescale 1ns/1ps

module tb_dijkstra_core;
    localparam int NUM_VERTICES = 1440;
    localparam int MAX_DEGREE = 11;
    localparam int DISTANCE_BITS = 32;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_BITS = $clog2(MAX_DEGREE + 1);
    localparam string ADJ_FILE = "adjacency1440.mem";
    localparam string DEGREE_FILE = "degree1440.mem";

    typedef logic [VERTEX_BITS-1:0] vertex_id_t;
    typedef logic [DISTANCE_BITS-1:0] distance_t;
    typedef struct packed {
        logic discovered;
        distance_t distance;
        vertex_id_t parent;
    } vertex_state_t;

    localparam vertex_id_t FIRST_SEED  = 1438;
    localparam vertex_id_t SECOND_SEED = 1439;
    localparam vertex_id_t NO_PARENT = '1;
    localparam distance_t INFINITE_DISTANCE = '1;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic start = 1'b0;
    logic done;

    vertex_id_t adjacency [0:NUM_VERTICES * MAX_DEGREE - 1];
    logic [DEGREE_BITS-1:0] degree [0:NUM_VERTICES - 1];
    int expected_distance [0:NUM_VERTICES - 1];

    always #5 clk = ~clk;

    dijkstra_core #(
        .NUM_VERTICES(NUM_VERTICES),
        .MAX_DEGREE(MAX_DEGREE),
        .DISTANCE_BITS(DISTANCE_BITS),
        .ADJ_FILE(ADJ_FILE),
        .DEGREE_FILE(DEGREE_FILE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .first_source_vertex(FIRST_SEED),
        .second_source_vertex(SECOND_SEED),
        .done(done)
    );

    task automatic build_reference();
        int fifo [0:NUM_VERTICES - 1];
        int head, tail;
        int vertex, neighbor;

        // Each vertex has MAX_DEGREE slots, but only "degree" entries are used.
        for (int v = 0; v < NUM_VERTICES; v++) begin
            expected_distance[v] = -1;  // Unreachable until we find it.
            for (int slot = 0; slot < int'(degree[v]); slot++) begin
                vertex_id_t entry;
                entry = adjacency[v * MAX_DEGREE + slot];
            end
        end

        head = 0;
        tail = 2;
        fifo[0] = int'(FIRST_SEED);
        fifo[1] = int'(SECOND_SEED);
        expected_distance[FIRST_SEED] = 0;
        expected_distance[SECOND_SEED] = 0;

        while (head < tail) begin
            vertex = fifo[head];
            head++;
            for (int slot = 0; slot < int'(degree[vertex]); slot++) begin
                neighbor = int'(adjacency[vertex * MAX_DEGREE + slot]);
                if (expected_distance[neighbor] == -1) begin
                    expected_distance[neighbor] = expected_distance[vertex] + 1;
                    fifo[tail] = neighbor;
                    tail++;
                end
            end
        end
    endtask

    function automatic bit has_edge(input int from_vertex, input int to_vertex);
        for (int slot = 0; slot < int'(degree[from_vertex]); slot++) begin
            if (int'(adjacency[from_vertex * MAX_DEGREE + slot]) == to_vertex)
                return 1'b1;
        end
        return 1'b0;
    endfunction

    task automatic check_results();
        vertex_state_t actual;
        int parent;

        for (int v = 0; v < NUM_VERTICES; v++) begin
            actual = dut.vertex_state_ram.vertex_state[v];

            if (expected_distance[v] == -1) begin
                if (actual !== {1'b0, INFINITE_DISTANCE, NO_PARENT})
                    $fatal(1, "Vertex %0d is unreachable but its state is %h", v, actual);
            end else begin
                if (actual.discovered !== 1'b1)
                    $fatal(1, "Vertex %0d should be discovered, got %b", v, actual.discovered);
                if (actual.distance !== distance_t'(expected_distance[v]))
                    $fatal(1, "Vertex %0d distance: expected %0d, got %0d",
                           v, expected_distance[v], actual.distance);

                if (v == int'(FIRST_SEED) || v == int'(SECOND_SEED)) begin
                    if (actual.parent !== NO_PARENT)
                        $fatal(1, "Seed %0d should have no parent, got %h", v, actual.parent);
                end 
                else begin
                    parent = int'(actual.parent);
                    // Any parent one hop closer along a real edge is valid.
                    if ($isunknown(actual.parent) || parent >= NUM_VERTICES)
                        $fatal(1, "Vertex %0d has an invalid parent ID: %h", v, actual.parent);
                    if (!has_edge(parent, v) || expected_distance[parent] != expected_distance[v] - 1)
                        $fatal(1, "Vertex %0d parent %0d is not on a shortest path", v, parent);
                end
            end
        end
    endtask

    initial begin
        $fopen(ADJ_FILE, "r");
        $fopen(DEGREE_FILE, "r");
        $readmemh(ADJ_FILE, adjacency);
        $readmemh(DEGREE_FILE, degree);
        build_reference();

        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        wait (done === 1'b1);
        @(negedge clk);
        check_results();
        $display("PASS: checked distances, discovery, and parents for all %0d vertices from sources %0d and %0d",
                NUM_VERTICES, FIRST_SEED, SECOND_SEED);
        $finish;
    end

    initial begin
        #5ms;
        $fatal(1, "Timed out");
    end
endmodule
