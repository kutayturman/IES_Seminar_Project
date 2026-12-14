`timescale 1ns/1ps

module tb_dijkstra_core_overflow;
    localparam int NUM_VERTICES = 5;
    localparam int MAX_DEGREE = 4;
    localparam int DISTANCE_BITS = 64;
    localparam int WEIGHT_VALUE_BITS = 64;
    localparam int WEIGHT_ID_BITS = 2;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_BITS = $clog2(MAX_DEGREE + 1);
    localparam int MAX_SEEDS = NUM_VERTICES;
    localparam int SEED_BITS = $clog2(MAX_SEEDS);
    localparam int SEED_COUNT_BITS = $clog2(MAX_SEEDS + 1);
    localparam string ADJ_FILE = "adjacency_overflow.mem";
    localparam string DEGREE_FILE = "degree_overflow.mem";

    typedef logic [VERTEX_BITS-1:0] vertex_id_t;
    typedef logic [DISTANCE_BITS-1:0] distance_t;
    typedef struct packed {
        logic discovered;
        distance_t distance;
        vertex_id_t parent;
    } vertex_state_t;

    localparam vertex_id_t FIRST_SEED  = 0;
    localparam vertex_id_t SECOND_SEED = 1;
    localparam vertex_id_t NO_PARENT = '1;
    localparam distance_t INFINITE_DISTANCE = 64'h7FFFFFFFFFFFFFFF;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic start = 1'b0;
    logic start_cycle_counter = 1'b0;
    logic [31:0] cycle_counter = 0;
    logic done;
    logic weight_write_en = 1'b0;
    logic [VERTEX_BITS-1:0] weight_write_addr = '0;
    logic [WEIGHT_VALUE_BITS-1:0] weight_write_value = '0;
    logic [WEIGHT_ID_BITS-1:0] weight_write_id = '0;
    logic seed_write_en = 1'b0;
    logic [SEED_BITS-1:0] seed_write_addr = '0;
    logic [VERTEX_BITS-1:0] seed_write_vertex = '0;
    logic [SEED_COUNT_BITS-1:0] seed_count = 2;

    vertex_id_t adjacency [0:NUM_VERTICES * MAX_DEGREE - 1];
    logic [DEGREE_BITS-1:0] degree [0:NUM_VERTICES - 1];
    longint expected_distance [0:NUM_VERTICES - 1];
    longint vertex_weights [0:NUM_VERTICES - 1];

    always #5 clk = ~clk;

    dijkstra_core #(
        .NUM_VERTICES(NUM_VERTICES),
        .MAX_DEGREE(MAX_DEGREE),
        .DISTANCE_BITS(DISTANCE_BITS),
        .WEIGHT_ID_BITS(WEIGHT_ID_BITS),
        .WEIGHT_VALUE_BITS(WEIGHT_VALUE_BITS),
        .ADJ_FILE(ADJ_FILE),
        .MAX_SEEDS(MAX_SEEDS),
        .DEGREE_FILE(DEGREE_FILE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .seed_write_en(seed_write_en),
        .seed_count(seed_count),
        .seed_write_addr(seed_write_addr),
        .seed_write_vertex(seed_write_vertex),

        .weight_write_en(weight_write_en),
        .weight_write_addr(weight_write_addr),
        .weight_write_value(weight_write_value),
        .weight_write_id(weight_write_id),

        .done(done)
    );

    task automatic build_reference();
        bit settled [0:NUM_VERTICES - 1];
        int best_vertex;
        int neighbor;
        longint candidate;

        for (int v = 0; v < NUM_VERTICES; v++) begin
            expected_distance[v] = -1;
            settled[v] = 1'b0;
        end

        // Starting vertices have distance zero, regardless of their weight.
        expected_distance[FIRST_SEED] = 0;
        expected_distance[SECOND_SEED] = 0;

        for (int step = 0; step < NUM_VERTICES; step++) begin
            best_vertex = -1;

            // Find the unsettled vertex with the smallest distance.
            for (int v = 0; v < NUM_VERTICES; v++) begin
                if (!settled[v] && expected_distance[v] >= 0) begin
                    if (best_vertex == -1)
                        best_vertex = v;
                    else if (expected_distance[v] <
                            expected_distance[best_vertex])
                        best_vertex = v;
                end
            end

            // No reachable vertices remain.
            if (best_vertex == -1)
                break;

            settled[best_vertex] = 1'b1;

            // Try reaching each neighbor through this vertex.
            for (int slot = 0;
                slot < int'(degree[best_vertex]);
                slot++) begin

                neighbor =
                    int'(adjacency[best_vertex * MAX_DEGREE + slot]);

                if (!settled[neighbor]) begin
                    if (vertex_weights[neighbor] >= longint'(INFINITE_DISTANCE) - expected_distance[best_vertex])
                        continue;
                    candidate = expected_distance[best_vertex]
                                + vertex_weights[neighbor];

                    if (expected_distance[neighbor] == -1 || candidate < expected_distance[neighbor])
                        expected_distance[neighbor] = candidate;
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
        distance_t max_distance;

        max_distance = 0;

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
                    if (!has_edge(parent, v) || expected_distance[parent] + vertex_weights[v] != expected_distance[v])
                        $fatal(1, "Vertex %0d parent %0d is not on a weighted shortest path", v, parent);
                end
            end
            if (actual.discovered && actual.distance > max_distance)
                max_distance = actual.distance;
        end
        $display("Maximum distance found: %0d", max_distance);
    endtask

    initial begin
        $fopen(ADJ_FILE, "r");
        $fopen(DEGREE_FILE, "r");

        $readmemh(ADJ_FILE, adjacency);
        $readmemh(DEGREE_FILE, degree);

        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        for (int query = 0; query < 2; query++) begin
            for (int v = 0; v < NUM_VERTICES; v++) begin
                case (v)
                    0: vertex_weights[v] = 64'sd1;
                    1: vertex_weights[v] = 64'sd1;
                    2: vertex_weights[v] = longint'(INFINITE_DISTANCE) - 1;
                    3: vertex_weights[v] = 64'sd1;
                    4: vertex_weights[v] = 64'sd2;
                    default: vertex_weights[v] = 64'sd1;
                endcase
            end
            build_reference();

            // Load the original overflow-test weights and class IDs.
            for (int v = 0; v < NUM_VERTICES; v++) begin
                @(negedge clk);
                weight_write_en   = 1'b1;
                weight_write_addr = VERTEX_BITS'(v);
                weight_write_value = WEIGHT_VALUE_BITS'(vertex_weights[v]);
                case (v)
                    0: weight_write_id = 2'd1;
                    1: weight_write_id = 2'd1;
                    2: weight_write_id = 2'd3;
                    3: weight_write_id = 2'd1;
                    4: weight_write_id = 2'd2;
                    default: weight_write_id = 2'd1;
                endcase
            end

            // The last weight was written at the intermediate rising edge.
            @(negedge clk);
            weight_write_en = 1'b0;

            // Load the same two original seeds through the new seed RAM interface.
            seed_write_en = 1'b1;
            seed_write_addr = '0;
            seed_write_vertex = FIRST_SEED;
            @(negedge clk);
            seed_write_addr = SEED_BITS'(1);
            seed_write_vertex = SECOND_SEED;
            @(negedge clk);
            seed_write_en = 1'b0;

            start = 1'b1;
            start_cycle_counter = 1'b1;

            @(negedge clk);
            start = 1'b0;

            wait (done === 1'b1);
            start_cycle_counter = 1'b0;

            @(negedge clk);
            check_results();

            $display("PASS: Query %0d checked all %0d vertices",
                    query + 1, NUM_VERTICES);

            $display("Query %0d completed after %0d cycles",
                    query + 1, cycle_counter);

            wait (done === 1'b0);
        end

        $finish;
    end

    initial begin
        #5ms;
        $fatal(1, "Timed out");
    end

    always_ff @(posedge clk ) begin
        if (!start_cycle_counter && !done) begin
            cycle_counter <= 32'b0;
        end
        else if (done == 1'b0) begin
            cycle_counter <= cycle_counter + 1;
        end
    end

endmodule
