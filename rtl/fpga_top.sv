`timescale 1ns/1ps

module fpga_top #(
    parameter bit SIMULATION = 1'b0 // To differentiate between simulation and board builds.
    // Honestly this feature was recommended by AI.
)(
    input logic clk_12mhz
);

    logic clk, clk_locked, rst_n;
    logic vio_reset, vio_start, start_prev;
    logic [10:0] vio_read_vertex;
    logic core_start, core_done, ready, busy, done_latched;
    logic [31:0] completed_cycles;

    // Asynchronous reset assertion, synchronous release.
    wire reset_n = clk_locked && !vio_reset;
    (* ASYNC_REG = "TRUE" *) logic [1:0] reset_sync = 2'b00;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) 
            reset_sync <= '0;
        else          
            reset_sync <= {reset_sync[0], 1'b1};
    end

    assign rst_n = reset_sync[1];

    // Load the fixed MinorMiner trace. Each weight ID maps to one
    // exact 64-bit weight in this trace, saving BRAM.
    (* rom_style = "distributed" *) logic [1:0] weight_ids [0:1439];
    (* rom_style = "distributed" *) logic [1:0] eligibility [0:1439];
    (* rom_style = "distributed" *) logic [10:0] seeds [0:8];

    initial begin
        $readmemh("trace_weight_ids.mem", weight_ids);
        $readmemh("trace_eligibility.mem", eligibility);
        $readmemh("trace_seeds.mem", seeds);
    end

    typedef enum logic [2:0] {
        READ_WEIGHT, 
        WRITE_WEIGHT, 
        READ_SEED, 
        WRITE_SEED,
        READY, 
        RUN, 
        RESULTS
    } state_t;

    state_t state;
    logic [10:0] load_addr;
    logic [1:0] weight_id;
    logic can_enter;
    logic [63:0] weight_value;
    logic [10:0] seed_vertex;
    logic weight_write_en, seed_write_en;

    // Read the ROMs one cycle before writing to the core.
    always_ff @(posedge clk) begin
        if (state == READ_WEIGHT) begin
            weight_id <= weight_ids[load_addr];
            can_enter <= eligibility[load_addr][0];
        end

        if (state == READ_SEED)
            seed_vertex <= seeds[load_addr[3:0]];

    end

    always_comb begin
        case (weight_id)
            2'd0: weight_value = 64'h0;
            2'd1: weight_value = 64'h1;
            2'd2: weight_value = 64'hFEA2CF;
            2'd3: weight_value = 64'hFD477B6C9565;
            default: weight_value = '0;
        endcase
    end

    assign weight_write_en = rst_n && (state == WRITE_WEIGHT);
    assign seed_write_en = rst_n && (state == WRITE_SEED);
    assign ready = (state == READY || state == RESULTS);
    assign busy = (state == RUN);
    assign done_latched = (state == RESULTS);
    assign core_start = rst_n && ready && vio_start && !start_prev;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= READ_WEIGHT;
            load_addr <= '0;
            completed_cycles <= '0;
            start_prev <= 1'b0;
        end 
        else begin
            start_prev <= vio_start;
            case (state)
                READ_WEIGHT: 
                    state <= WRITE_WEIGHT;
                
                WRITE_WEIGHT: begin
                    if (load_addr == 11'd1439) begin
                        load_addr <= '0;
                        state <= READ_SEED;
                    end else begin
                        load_addr <= load_addr + 1'b1;
                        state <= READ_WEIGHT;
                    end
                end
                
                READ_SEED: 
                    state <= WRITE_SEED;
                
                WRITE_SEED: begin
                    if (load_addr == 11'd8) 
                        state <= READY;
                    else begin
                        load_addr <= load_addr + 1'b1;
                        state <= READ_SEED;
                    end
                end
                
                READY, RESULTS: if (core_start) begin
                    completed_cycles <= 32'd1; // Count the start edge.
                    state <= RUN;
                end
                RUN: 
                if (core_done) 
                    state <= RESULTS;
                else 
                    completed_cycles <= completed_cycles + 1'b1;
                default: 
                    state <= READ_WEIGHT;
            endcase
        end
    end

    // Results are readable on lane 0 once the core is idle.
    logic [3:0][10:0] read_addr, vertex_parent;
    logic [3:0][63:0] vertex_distance;
    logic [3:0] vertex_discovered;
    
    assign read_addr = {33'b0, (vio_read_vertex < 11'd1440)
                              ? vio_read_vertex : 11'd0};

    dijkstra_core #(
        .NUM_VERTICES(1440), 
        .MAX_SEEDS(1440), 
        .MAX_DEGREE(11),
        .ADJ_FILE("trace_adjacency.mem"), 
        .DEGREE_FILE("trace_degree.mem"),
        .DISTANCE_BITS(64), 
        .WEIGHT_VALUE_BITS(64), 
        .WEIGHT_ID_BITS(2),
        .NUM_FIFO(4), 
        .NUM_LANES(4), 
        .NUM_BANKS(8)
    ) dut (
        .clk(clk), 
        .rst_n(rst_n), 
        .start(core_start), 
        .done(core_done),
        .weight_write_en(weight_write_en), 
        .weight_write_addr(load_addr),
        .weight_write_id(weight_id), 
        .weight_write_value(weight_value),
        .can_enter_in(can_enter), 
        .seed_count(11'd9),
        .seed_write_en(seed_write_en), 
        .seed_write_addr(load_addr),
        .seed_write_vertex(seed_vertex), 
        .external_vertex_read_addr(read_addr),
        .vertex_distance(vertex_distance), 
        .vertex_parent(vertex_parent),
        .vertex_discovered(vertex_discovered)
    );

    // In simulation the testbench bypasses the two Vivado IP blocks.
    // Again, this feature was recommended by AI.
    generate
        if (SIMULATION) begin : sim
            assign clk = clk_12mhz;
            assign clk_locked = 1'b1;
        end 
        else begin : board
            clk_wiz_0 clock_gen (
                .clk_in1(clk_12mhz), 
                .clk_out1(clk), 
                .locked(clk_locked)
            );
            vio_0 vio (
                .clk(clk), 
                .probe_in0(clk_locked), 
                .probe_in1(ready),
                .probe_in2(busy), 
                .probe_in3(done_latched),
                .probe_in4(completed_cycles), 
                .probe_in5(vertex_distance[0]),
                .probe_in6(vertex_parent[0]), 
                .probe_in7(vertex_discovered[0]),
                .probe_out0(vio_reset), 
                .probe_out1(vio_start),
                .probe_out2(vio_read_vertex)
            );
        end
    endgenerate
endmodule
