`timescale 1ns/1ps

module tb_dijkstra_core_multiquery;
    localparam int NUM_QUERIES = 14;
    localparam int NUM_VERTICES = 1440;
    localparam int MAX_DEGREE = 11;
    localparam int DISTANCE_BITS = 64;
    localparam int WEIGHT_VALUE_BITS = 64;
    localparam int WEIGHT_ID_BITS = 2;
    localparam int NUM_LANES = 16;
    localparam int NUM_BANKS = 32;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_BITS = $clog2(MAX_DEGREE + 1);
    localparam int MAX_SEEDS = NUM_VERTICES;
    localparam int SEED_BITS = $clog2(MAX_SEEDS);
    localparam int SEED_COUNT_BITS = $clog2(MAX_SEEDS + 1);
    localparam int ENTRIES = NUM_QUERIES * NUM_VERTICES;
    localparam string ADJ_FILE = "multiquery_adjacency.mem";
    localparam string DEGREE_FILE = "multiquery_degree.mem";

    typedef logic [VERTEX_BITS-1:0] vertex_id_t;
    typedef logic [DISTANCE_BITS-1:0] distance_t;
    localparam vertex_id_t NO_PARENT = '1;
    localparam distance_t INFINITE_DISTANCE = 64'h7FFFFFFFFFFFFFFF;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic start = 1'b0;
    logic done;
    logic start_cycle_counter = 1'b0;
    logic [31:0] cycle_counter = 0;
    logic [31:0] completed_cycles = 0;

    logic weight_write_en = 1'b0;
    vertex_id_t weight_write_addr = '0;
    logic [WEIGHT_VALUE_BITS-1:0] weight_write_value = '0;
    logic [WEIGHT_ID_BITS-1:0] weight_write_id = '0;
    logic can_enter_in = 1'b0;
    logic seed_write_en = 1'b0;
    logic [SEED_BITS-1:0] seed_write_addr = '0;
    vertex_id_t seed_write_vertex = '0;
    logic [SEED_COUNT_BITS-1:0] seed_count = '0;

    vertex_id_t adjacency [0:NUM_VERTICES * MAX_DEGREE - 1];
    logic [DEGREE_BITS-1:0] degree [0:NUM_VERTICES-1];
    logic [31:0] call_ids [0:NUM_QUERIES-1];
    logic [SEED_COUNT_BITS-1:0] seed_counts [0:NUM_QUERIES-1];
    vertex_id_t seeds [0:ENTRIES-1];
    distance_t expected [0:ENTRIES-1];
    distance_t weights [0:ENTRIES-1];
    logic [WEIGHT_ID_BITS-1:0] weight_ids [0:ENTRIES-1];
    logic eligibility [0:ENTRIES-1];

    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] external_vertex_read_addr = '0;
    logic [NUM_LANES-1:0][DISTANCE_BITS-1:0] vertex_distance;
    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] vertex_parent;
    logic [NUM_LANES-1:0] vertex_discovered;

    always #5 clk = ~clk;

    dijkstra_core #(
        .NUM_VERTICES(NUM_VERTICES),
        .MAX_DEGREE(MAX_DEGREE),
        .DISTANCE_BITS(DISTANCE_BITS),
        .WEIGHT_ID_BITS(WEIGHT_ID_BITS),
        .WEIGHT_VALUE_BITS(WEIGHT_VALUE_BITS),
        .ADJ_FILE(ADJ_FILE),
        .DEGREE_FILE(DEGREE_FILE),
        .MAX_SEEDS(MAX_SEEDS),
        .NUM_LANES(NUM_LANES),
        .NUM_BANKS(NUM_BANKS)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .done(done),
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
        .vertex_discovered(vertex_discovered)
    );

    function automatic bit is_seed(input int query, input int vertex);
        for (int s = 0; s < int'(seed_counts[query]); s++)
            if (seeds[query * NUM_VERTICES + s] == vertex)
                return 1'b1;
        return 1'b0;
    endfunction

    function automatic bit has_edge(input int from_vertex, input int to_vertex);
        for (int slot = 0; slot < int'(degree[from_vertex]); slot++)
            if (int'(adjacency[from_vertex * MAX_DEGREE + slot]) == to_vertex)
                return 1'b1;
        return 1'b0;
    endfunction

    task automatic check_results(input int query);
        int base, parent, reachable, unreachable;
        base = query * NUM_VERTICES;
        reachable = 0;
        unreachable = 0;
        for (int v = 0; v < NUM_VERTICES; v++) begin
            external_vertex_read_addr[0] = VERTEX_BITS'(v);
            @(negedge clk);
            if ($isunknown(expected[base + v]))
                $fatal(1, "Call %0d, vertex %0d: unknown reference", call_ids[query], v);
            if (expected[base + v] == INFINITE_DISTANCE) begin
                if ({vertex_discovered[0], vertex_distance[0], vertex_parent[0]} !==
                    {1'b0, INFINITE_DISTANCE, NO_PARENT})
                    $fatal(1, "Call %0d: incorrect unreachable state at vertex %0d", call_ids[query], v);
                unreachable++;
            end else begin
                if (vertex_discovered[0] !== 1'b1 ||
                    vertex_distance[0] !== expected[base + v])
                    $fatal(1, "Call %0d, vertex %0d: expected %0d, got %0d, discovered=%b",
                           call_ids[query], v, expected[base + v],
                           vertex_distance[0], vertex_discovered[0]);
                reachable++;
                if (is_seed(query, v)) begin
                    if (vertex_parent[0] !== NO_PARENT)
                        $fatal(1, "Call %0d: seed %0d has a parent", call_ids[query], v);
                end else begin
                    parent = int'(vertex_parent[0]);
                    if ($isunknown(vertex_parent[0]) || parent >= NUM_VERTICES)
                        $fatal(1, "Call %0d: invalid parent of %0d", call_ids[query], v);
                    if (expected[base + parent] >= INFINITE_DISTANCE || !has_edge(parent, v) ||
                        expected[base + parent] + weights[base + v] != expected[base + v])
                        $fatal(1, "Call %0d: parent %0d of %0d is not on a shortest path",
                               call_ids[query], parent, v);
                end
            end
        end

        $display("V4_QUERY call=%0d seeds=%0d cycles=%0d reachable=%0d unreachable=%0d PASS",
                 call_ids[query], seed_counts[query], completed_cycles, reachable, unreachable);
    endtask

    initial begin
        $readmemh(ADJ_FILE, adjacency);
        $readmemh(DEGREE_FILE, degree);
        $readmemh("multiquery_calls.mem", call_ids);
        $readmemh("multiquery_seed_counts.mem", seed_counts);
        $readmemh("multiquery_seeds.mem", seeds);
        $readmemh("multiquery_expected.mem", expected);
        $readmemh("multiquery_weights.mem", weights);
        $readmemh("multiquery_weight_ids.mem", weight_ids);
        $readmemh("multiquery_eligible.mem", eligibility);

        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        for (int query = 0; query < NUM_QUERIES; query++) begin
            if ($isunknown(call_ids[query]) || $isunknown(seed_counts[query]) ||
                seed_counts[query] == 0 || seed_counts[query] > MAX_SEEDS)
                $fatal(1, "Invalid query metadata at index %0d", query);
            seed_count = seed_counts[query];
            for (int v = 0; v < NUM_VERTICES; v++) begin
                @(negedge clk);
                if ($isunknown({weights[query * NUM_VERTICES + v],
                                weight_ids[query * NUM_VERTICES + v],
                                eligibility[query * NUM_VERTICES + v]}))
                    $fatal(1, "Unknown weight input, query %0d vertex %0d", query, v);
                weight_write_en = 1'b1;
                weight_write_addr = VERTEX_BITS'(v);
                weight_write_value = weights[query * NUM_VERTICES + v];
                weight_write_id = weight_ids[query * NUM_VERTICES + v];
                can_enter_in = eligibility[query * NUM_VERTICES + v];
            end
            @(negedge clk);
            weight_write_en = 1'b0;
            seed_write_en = 1'b1;
            for (int s = 0; s < int'(seed_count); s++) begin
                seed_write_addr = SEED_BITS'(s);
                seed_write_vertex = seeds[query * NUM_VERTICES + s];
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
            check_results(query);
        end
        $display("PASS: all %0d MinorMiner queries validated", NUM_QUERIES);
        $display("Number of lanes: %0d, Number of banks: %0d", NUM_LANES, NUM_BANKS);
        $finish;
    end

    initial begin
        #(NUM_QUERIES * 10ms);
        $fatal(1, "Multi-query test timed out");
    end

    always_ff @(posedge clk) begin
        if (!start_cycle_counter && !done)
            cycle_counter <= 32'b0;
        else if (done == 1'b0)
            cycle_counter <= cycle_counter + 1;
    end
endmodule
