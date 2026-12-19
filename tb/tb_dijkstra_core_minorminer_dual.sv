`timescale 1ns/1ps

module tb_dijkstra_core_minorminer_dual;
    localparam int NUM_VERTICES = 1440;
    localparam int MAX_DEGREE = 11;
    localparam int DISTANCE_BITS = 64;
    localparam int WEIGHT_VALUE_BITS = 64;
    localparam int WEIGHT_ID_BITS = 2;
    localparam int NUM_LANES = 8;
    localparam int NUM_BANKS = 16;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_BITS = $clog2(MAX_DEGREE + 1);
    localparam int MAX_SEEDS = NUM_VERTICES;
    localparam int SEED_BITS = $clog2(MAX_SEEDS);
    localparam int SEED_COUNT_BITS = $clog2(MAX_SEEDS + 1);
    localparam string ADJ_FILE = "trace_adjacency.mem";
    localparam string DEGREE_FILE = "trace_degree.mem";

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

    vertex_id_t adjacency [0:NUM_VERTICES * MAX_DEGREE - 1];
    logic [DEGREE_BITS-1:0] degree [0:NUM_VERTICES - 1];
    longint expected_distance [0:NUM_VERTICES - 1];
    longint vertex_weights [0:NUM_VERTICES - 1];
    logic vertex_eligible [0:NUM_VERTICES-1];
    logic [WEIGHT_ID_BITS-1:0] weight_ids [0:NUM_VERTICES - 1];

    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] external_vertex_read_addr;
    logic [NUM_LANES-1:0][DISTANCE_BITS-1:0] vertex_distance;
    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] vertex_parent;
    logic [NUM_LANES-1:0] vertex_discovered;

    localparam int NUM_STATES = 14;
    int unsigned state_cycles [0:NUM_STATES-1];

    always #5 clk = ~clk;

    dijkstra_core #(
        .NUM_VERTICES(NUM_VERTICES),
        .MAX_DEGREE(MAX_DEGREE),
        .DISTANCE_BITS(DISTANCE_BITS),
        .WEIGHT_ID_BITS(WEIGHT_ID_BITS),
        .WEIGHT_VALUE_BITS(WEIGHT_VALUE_BITS),
        .ADJ_FILE(ADJ_FILE),
        .MAX_SEEDS(MAX_SEEDS),
        .NUM_BANKS(NUM_BANKS),
        .NUM_LANES(NUM_LANES),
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
        .done(done),
        .vertex_distance(vertex_distance),
        .vertex_parent(vertex_parent),
        .vertex_discovered(vertex_discovered)
    );

    function automatic bit is_seed(input int vertex);
        for(int s = 0; s < seed_count; s++) begin
            if(seeds[s] == vertex)
            return 1;
        end

        return 0;
    endfunction;

    function automatic bit has_edge(input int from_vertex, input int to_vertex);
        for (int slot = 0; slot < int'(degree[from_vertex]); slot++) begin
            if (int'(adjacency[from_vertex * MAX_DEGREE + slot]) == to_vertex)
                return 1'b1;
        end
        return 1'b0;
    endfunction

    task automatic print_profiling();
        $display("Cycle count: %0d", cycle_counter);
        for (int i = 0; i < NUM_STATES; i++) begin
            $display("State %0d: %0d cycles", i, state_cycles[i]);
        end
    endtask


    task automatic check_results();
        vertex_state_t actual;
        int parent;
        distance_t max_distance;
        int reachable_count = 0;
        int unreachable_count = 0;

        max_distance = 0;

        for (int v = 0; v < NUM_VERTICES; v++) begin
            external_vertex_read_addr = VERTEX_BITS'(v);
            @(negedge clk);

            actual.discovered = vertex_discovered;
            actual.distance   = vertex_distance;
            actual.parent     = vertex_parent;

            if (expected_distance[v] == INFINITE_DISTANCE) begin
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
                    if (expected_distance[parent] >= INFINITE_DISTANCE)
                        $fatal(1, "Vertex %0d parent %0d is not reachable", v, parent);
                    if (!has_edge(parent, v) || expected_distance[parent] + vertex_weights[v] != expected_distance[v])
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

        $readmemh(ADJ_FILE, adjacency);
        $readmemh(DEGREE_FILE, degree);
        $readmemh("trace_seeds.mem", seeds, 0, seed_count - 1);        
        $readmemh("trace_weights.mem", vertex_weights);
        $readmemh("trace_weight_ids.mem", weight_ids);
        $readmemh("trace_eligibility.mem", vertex_eligible);
        $readmemh("trace_expected.mem", expected_distance);

        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        @(negedge clk);

        for (int v = 0; v < NUM_VERTICES; v++) begin
            @(negedge clk);
            can_enter_in = vertex_eligible[v];
            weight_write_en   = 1'b1;
            weight_write_addr = VERTEX_BITS'(v);
            weight_write_value = WEIGHT_VALUE_BITS'(vertex_weights[v]);
            weight_write_id = weight_ids[v];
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
        $display("Completed after %0d cycles", cycle_counter);
        print_profiling();

        wait (done === 1'b0);
        @(negedge clk);

        check_results();
        $display("PASS: Checked all %0d vertices", NUM_VERTICES);

        $finish;
    end


    initial begin
        #10ms;
        $fatal(1, "Timed out");
    end

    always_ff @(posedge clk ) begin
        if (!start_cycle_counter && !done) begin
            cycle_counter <= 32'b0;
            for (int i = 0; i < NUM_STATES; i++) begin
                state_cycles[i] <= 0;
            end
        end
        else if (done == 1'b0) begin
            cycle_counter <= cycle_counter + 1;
            state_cycles[dut.current_state] <= state_cycles[dut.current_state] + 1;
        end
    end 

endmodule
