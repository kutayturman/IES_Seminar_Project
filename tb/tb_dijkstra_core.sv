`timescale 1ns/1ps

module tb_dijkstra_core;
    localparam int NUM_VERTICES = 1440;
    localparam int MAX_DEGREE = 11;
    localparam int DISTANCE_BITS = 64;
    localparam int WEIGHT_VALUE_BITS = 64;
    localparam int WEIGHT_ID_BITS = 2;
    localparam int NUM_LANES = 4;
    localparam int NUM_BANKS = 8;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_BITS = $clog2(MAX_DEGREE + 1);
    localparam int MAX_SEEDS = NUM_VERTICES;
    localparam int SEED_BITS = $clog2(MAX_SEEDS);
    localparam int SEED_COUNT_BITS = $clog2(MAX_SEEDS + 1);
    localparam string ADJ_FILE = "adjacency1440.mem";
    localparam string DEGREE_FILE = "degree1440.mem";

    typedef logic [VERTEX_BITS-1:0] vertex_id_t;
    typedef logic [DISTANCE_BITS-1:0] distance_t;
    typedef struct packed {
        logic discovered;
        distance_t distance;
        vertex_id_t parent;
    } vertex_state_t;

    vertex_id_t seeds [0:MAX_SEEDS-1];
    localparam vertex_id_t NO_PARENT = '1;
    localparam distance_t INFINITE_DISTANCE = 64'h7FFFFFFFFFFFFFFF;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic start = 1'b0;
    logic start_cycle_counter = 1'b0;
    logic [31:0] cycle_counter = 0;
    logic [31:0] completed_cycles = 0;
    logic done;
    logic weight_write_en = 1'b0;
    logic [VERTEX_BITS-1:0] weight_write_addr = '0;
    logic [WEIGHT_VALUE_BITS-1:0] weight_write_value = '0;
    logic [WEIGHT_ID_BITS-1:0] weight_write_id = '0;
    logic seed_write_en = 1'b0;
    logic [SEED_BITS-1:0] seed_write_addr = '0;
    logic [VERTEX_BITS-1:0] seed_write_vertex = '0;
    logic [SEED_COUNT_BITS-1:0] seed_count = 9;
    logic can_enter_in;

    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] external_vertex_read_addr = '0;
    logic [NUM_LANES-1:0][DISTANCE_BITS-1:0] vertex_distance;
    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] vertex_parent;
    logic [NUM_LANES-1:0] vertex_discovered;

    vertex_id_t adjacency [0:NUM_VERTICES * MAX_DEGREE - 1];
    logic [DEGREE_BITS-1:0] degree [0:NUM_VERTICES - 1];
    longint expected_distance [0:NUM_VERTICES - 1];
    longint vertex_weights [0:NUM_VERTICES - 1];
    logic vertex_eligible [0:NUM_VERTICES-1];

    always #5 clk = ~clk;

    dijkstra_core #(
        .NUM_VERTICES(NUM_VERTICES),
        .MAX_DEGREE(MAX_DEGREE),
        .DISTANCE_BITS(DISTANCE_BITS),
        .WEIGHT_ID_BITS(WEIGHT_ID_BITS),
        .WEIGHT_VALUE_BITS(WEIGHT_VALUE_BITS),
        .ADJ_FILE(ADJ_FILE),
        .MAX_SEEDS(MAX_SEEDS),
        .NUM_LANES(NUM_LANES),
        .NUM_BANKS(NUM_BANKS),
        .DEGREE_FILE(DEGREE_FILE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .seed_write_en(seed_write_en),
        .seed_count(seed_count),
        .seed_write_addr(seed_write_addr),
        .seed_write_vertex(seed_write_vertex),
        .can_enter_in(can_enter_in),
        .weight_write_en(weight_write_en),
        .weight_write_addr(weight_write_addr),
        .weight_write_value(weight_write_value),
        .weight_write_id(weight_write_id),
        .external_vertex_read_addr(external_vertex_read_addr),
        .vertex_distance(vertex_distance),
        .vertex_parent(vertex_parent),
        .vertex_discovered(vertex_discovered),
        .done(done)
    );

    function automatic bit is_seed(input int vertex);
        for(int s = 0; s < seed_count; s++) begin
            if(seeds[s] == vertex)
            return 1;
        end

        return 0;
    endfunction;
    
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
        for (int s = 0; s < seed_count; s++) begin
            expected_distance[seeds[s]] = 0;
        end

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
                    if ((vertex_weights[neighbor] >= longint'(INFINITE_DISTANCE) - expected_distance[best_vertex]) || !vertex_eligible[neighbor])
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
        int reachable_count = 0;
        int unreachable_count = 0;

        max_distance = 0;

        for (int v = 0; v < NUM_VERTICES; v++) begin
            // V4 exposes a synchronous read port in IDLE. Use lane 0.
            external_vertex_read_addr[0] = VERTEX_BITS'(v);
            @(negedge clk);
            actual.discovered = vertex_discovered[0];
            actual.distance   = vertex_distance[0];
            actual.parent     = vertex_parent[0];

            if (expected_distance[v] == -1) begin
                if (actual !== {1'b0, INFINITE_DISTANCE, NO_PARENT})
                    $fatal(1, "Vertex %0d is unreachable but its state is %h", v, actual);
                unreachable_count++;
            end else begin
                if (actual.discovered !== 1'b1)
                    $fatal(1, "Vertex %0d should be discovered, got %b", v, actual.discovered);
                if (actual.distance !== distance_t'(expected_distance[v]))
                    $fatal(1, "Vertex %0d distance: expected %0d, got %0d",
                           v, expected_distance[v], actual.distance);
                reachable_count++;

                if(is_seed(v)) begin
                    if (actual.parent !== NO_PARENT)
                        $fatal(1, "Seed %0d should have no parent, got %h", v, actual.parent);
                end 
                else begin
                    parent = int'(actual.parent);
                    // Any parent one hop closer along a real edge is valid.
                    if ($isunknown(actual.parent) || parent >= NUM_VERTICES)
                        $fatal(1, "Vertex %0d has an invalid parent ID: %h", v, actual.parent);
                    if (expected_distance[parent] < 0 || !has_edge(parent, v) ||
                        expected_distance[parent] + vertex_weights[v] != expected_distance[v])
                        $fatal(1, "Vertex %0d parent %0d is not on a weighted shortest path", v, parent);
                end
            end
            if (actual.discovered && actual.distance > max_distance)
                max_distance = actual.distance;
        end
        $display("Maximum distance found: %0d", max_distance);
        $display("Reachable vertices: %0d", reachable_count);
        $display("Unreachable vertices: %0d", unreachable_count);
    endtask

    initial begin
        $fopen(ADJ_FILE, "r");
        $fopen(DEGREE_FILE, "r");
        $readmemh(ADJ_FILE, adjacency);
        $readmemh(DEGREE_FILE, degree);

        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        /*seed_count = 9;
        seeds[0] = 795;
        seeds[1] = 797;
        seeds[2] = 798;
        seeds[3] = 839;
        seeds[4] = 1119;
        seeds[5] = 1039;
        seeds[6] = 919;
        seeds[7] = 958;
        seeds[8] = 998;*/

        //build_reference();

        for (int query = 0; query < 5; query++) begin
            // Set the current seeds before computing vertex eligibility.
            case (query)
                0: begin
                    seed_count = NUM_VERTICES;

                    for (int s = 0; s < seed_count; s++)
                        seeds[s] = vertex_id_t'(s);
                end

                1, 4: begin
                    seed_count = 1;
                    seeds[0] = 720;
                end

                2, 3: begin
                    seed_count = 2;
                    seeds[0] = 1438;
                    seeds[1] = 1439;
                end
            endcase

            for (int v = 0; v < NUM_VERTICES; v++) begin
                case (query)
                    0, 1: vertex_eligible[v] = 1'b1;
                    2: vertex_eligible[v] = (v % 5 != 0) || is_seed(v);
                    3: vertex_eligible[v] = is_seed(v);
                    4: vertex_eligible[v] = (v % 5 != 0);
                endcase
            end
            for (int v = 0; v < NUM_VERTICES; v++) begin
                case ((v + query) % 3) 
                    0: vertex_weights[v] = 64'sd1;
                    1: vertex_weights[v] = 64'sd16687823;
                    2: vertex_weights[v] = 64'sd278483455219045;
                    default: vertex_weights[v] = 64'sd1;
                endcase
            end

            build_reference();
            // Load the entry cost, class ID and eligibility for every vertex.
               for (int v = 0; v < NUM_VERTICES; v++) begin
                    @(negedge clk);
                    can_enter_in = vertex_eligible[v];
                    weight_write_en   = 1'b1;
                    weight_write_addr = VERTEX_BITS'(v);
                    weight_write_value = WEIGHT_VALUE_BITS'(vertex_weights[v]);
                    weight_write_id    = WEIGHT_ID_BITS'(1 + ((v + query) % 3));
                end

                @(negedge clk);

                weight_write_en = 1'b0;
                seed_write_en = 1'b1;

                for(int s = 0; s < seed_count; s++) begin
                    seed_write_addr = s;
                    seed_write_vertex = seeds[s];
                    @(negedge clk);
                end

                seed_write_en = 1'b0;
                start = 1'b1;
                start_cycle_counter = 1'b1;

                @(negedge clk);
                start = 1'b0;

                wait (done === 1'b1);
                start_cycle_counter = 1'b0;

                @(negedge clk);
                completed_cycles = cycle_counter;
                wait (done === 1'b0);
                @(negedge clk);
                check_results();

                $display("PASS: Query %0d checked all %0d vertices",
                        query + 1, NUM_VERTICES);

                $display("Query %0d completed after %0d cycles",
                        query + 1, completed_cycles);
        end

        $finish;
    end

    initial begin
        #10ms;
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
