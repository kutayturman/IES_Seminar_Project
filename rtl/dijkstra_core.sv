module dijkstra_core #(
    parameter int NUM_VERTICES = 1440,
    parameter int MAX_SEEDS = NUM_VERTICES,
    parameter int MAX_DEGREE = 11,
    parameter string ADJ_FILE = "adjacency1440.mem",
    parameter string DEGREE_FILE = "degree1440.mem",
    parameter int DISTANCE_BITS = 64,
    parameter int WEIGHT_VALUE_BITS = 64,
    parameter int WEIGHT_ID_BITS = 2,
    parameter int NUM_FIFO = 4,
    parameter int NUM_LANES = 4,
    parameter int NUM_BANKS = 8,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int FIFO_BITS = $clog2(NUM_FIFO),
    localparam int SEED_BITS = $clog2(MAX_SEEDS),
    localparam int SEED_COUNT_BITS = $clog2(MAX_SEEDS + 1),
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS
    )(
    input logic clk,
    input logic rst_n,
    input logic start,
    input logic weight_write_en,
    input logic seed_write_en,
    input logic can_enter_in,
    input logic [VERTEX_BITS-1:0] weight_write_addr,
    input logic [WEIGHT_VALUE_BITS-1:0] weight_write_value,
    input logic [WEIGHT_ID_BITS-1:0] weight_write_id,
    input logic [SEED_COUNT_BITS-1:0] seed_count,
    input logic [SEED_BITS-1:0] seed_write_addr,
    input logic [VERTEX_BITS-1:0] seed_write_vertex,
    input logic [NUM_LANES-1:0][VERTEX_BITS-1:0] external_vertex_read_addr,
    output logic done,
    output logic [NUM_LANES-1:0][DISTANCE_BITS-1:0] vertex_distance,
    output logic [NUM_LANES-1:0][VERTEX_BITS-1:0] vertex_parent,
    output logic [NUM_LANES-1:0] vertex_discovered
);

typedef enum logic [3:0] {
    IDLE,
    CLEAR_STATE,
    READ_SEED,
    SEED_SOURCE,
    READ_NEIGHBOR,
    CHECK_NEIGHBOR,
    PROCESS_NEIGHBOR,
    WAIT_NEIGHBOR_ENQUEUE,
    ENQUEUE_SOURCE,
    WAIT_SOURCE_ENQUEUE,
    PICK_NEXT,
    WAIT_DEQUEUE,
    DONE
} state_t;

typedef struct packed {
    logic discovered;
    logic [DISTANCE_BITS-1:0] distance;
    logic [VERTEX_BITS-1:0] parent; // Parent vertex ID, 2047 is no parent
} vertex_state_t;

state_t current_state, next_state;

localparam longint INFINITE_DISTANCE = 64'h7FFFFFFFFFFFFFFF;

logic init_done;
logic [NUM_LANES-1:0][VERTEX_BITS-1:0] write_addr;
vertex_state_t [NUM_LANES-1:0] vertex_write;
vertex_state_t [NUM_LANES-1:0] vertex_read;

logic [VERTEX_BITS-1:0] vertex_id;
logic [VERTEX_BITS-1:0] clear_addr;
logic [DISTANCE_BITS-1:0] current_distance;
logic [NUM_LANES-1:0][DISTANCE_BITS:0] extended_distance;

logic [NUM_LANES-1:0][VERTEX_BITS-1:0] neighbor_out;
logic [NUM_LANES-1:0][VERTEX_BITS-1:0] neighbor_id;

logic enq_valid;
logic [FIFO_BITS-1:0] enq_fifo;
logic [VERTEX_BITS-1:0] enq_vertex;
logic [DISTANCE_BITS-1:0] enq_distance;
logic deq_valid;
logic queue_busy;
logic queue_done;
logic [FIFO_BITS-1:0] selected_fifo;
logic [VERTEX_BITS-1:0] vertex_out;
logic [DISTANCE_BITS-1:0] distance_out;
logic valid_out;

logic [NUM_LANES-1:0][WEIGHT_VALUE_BITS-1:0] current_weight_value;
logic [NUM_LANES-1:0][WEIGHT_ID_BITS-1:0] current_weight_id;

logic expand_start, expand_busy, expand_done;
logic [NUM_LANES-1:0] neighbor_valid, neighbor_ready;

logic [SEED_BITS-1:0] seed_read_addr;
logic [VERTEX_BITS-1:0] seed_read_vertex;
logic [SEED_COUNT_BITS-1:0] seed_index;
logic [SEED_COUNT_BITS-1:0] seed_count_reg;

logic [NUM_LANES-1:0] can_enter_out;
logic expand_done_reg;
logic [NUM_LANES-1:0][VERTEX_BITS-1:0] internal_vertex_read_addr;
logic [NUM_LANES-1:0][VERTEX_BITS-1:0] vertex_read_addr;

logic [NUM_LANES-1:0] write_valid_state;
logic [NUM_LANES-1:0] read_valid_state;
logic [NUM_LANES-1:0] read_ready_state;
logic [NUM_LANES-1:0] read_data_valid_state;
logic [NUM_LANES-1:0] write_ready_state;

logic [NUM_LANES-1:0] read_valid_weight;
logic [NUM_LANES-1:0] read_ready_weight;
logic [NUM_LANES-1:0] read_data_valid_weight;

logic [NUM_LANES-1:0] lane_read_issued;
logic [NUM_LANES-1:0] batch_lanes;

vertex_state_t [NUM_LANES-1:0] vertex_reg;
logic [NUM_LANES-1:0][WEIGHT_VALUE_BITS-1:0] weight_value_reg;
logic [NUM_LANES-1:0][WEIGHT_ID_BITS-1:0] weight_id_reg;
logic [NUM_LANES-1:0] can_enter_reg;

logic move_to_check;
logic found_neighbor;
logic [NUM_LANES-1:0] found_lane;
logic [NUM_LANES-1:0] selected_lane; 
logic [NUM_LANES-1:0] candidate_lanes;
logic [NUM_LANES-1:0] remaining_candidates;
logic [NUM_LANES-1:0] lane_discovered;
logic [NUM_LANES-1:0] lane_can_enter;
logic discard_batch;
logic [NUM_LANES-1:0] accepted_lanes;

logic [NUM_LANES-1:0][VERTEX_BITS-1:0] ram_write_addr;

logic fetch_on_push;
logic issue_group; 
logic fresh_group;

logic commit_valid;
logic [VERTEX_BITS-1:0] commit_addr;
vertex_state_t commit_data;

localparam logic [STATE_BITS-1:0] vertex_init = {1'b0, INFINITE_DISTANCE, {VERTEX_BITS{1'b1}}};
localparam logic [STATE_BITS-1:0] vertex_seed = {1'b1, {DISTANCE_BITS{1'b0}}, {VERTEX_BITS{1'b1}}};
localparam int CLEAR_WIDTH = 1 << ($clog2((NUM_LANES < NUM_BANKS ? NUM_LANES : NUM_BANKS) + 1) - 1);
localparam int LANE_BITS  = (NUM_LANES > 1) ? $clog2(NUM_LANES) : 1;

//Remaps vertex IDs at the RAM ports to reduce bank conflicts between
//accesses spaced by NUM_BANKS (or odd multiples of it). Even rows stay unchanged;
//odd rows swap the lower and upper half of the banks.
//Skips any partial last row so addresses stay in bounds and unique. 
//Everything outside the RAMs still uses the original vertex IDs. The code was written by me
//but the function logic was recommended by AI.
function automatic logic [VERTEX_BITS-1:0] ram_addr(
    input logic [VERTEX_BITS-1:0] v
);
    if (NUM_BANKS <= 1 ||
        (NUM_BANKS & (NUM_BANKS - 1)) != 0)
        return v;

    if (NUM_VERTICES % NUM_BANKS != 0 &&
        int'(v) >= (NUM_VERTICES / NUM_BANKS) * NUM_BANKS)
        return v;

    return v ^ ((v & VERTEX_BITS'(NUM_BANKS)) >> 1);
endfunction

assign init_done = (int'(clear_addr) + CLEAR_WIDTH >= NUM_VERTICES) && current_state == CLEAR_STATE;
assign done = (current_state == DONE);
assign expand_start = deq_valid;
assign seed_read_addr = SEED_BITS'(seed_index);

//Have all the lanes in this batch had their read requests accepted? If so move to CHECK_NEIGHBOR
assign move_to_check = ((|batch_lanes) && ((lane_read_issued & batch_lanes) == batch_lanes));

//Have we finished the batch reads and found nothing that needs processing?
assign discard_batch = (current_state == READ_NEIGHBOR) &&
                       move_to_check &&
                       !(|candidate_lanes);

assign accepted_lanes = neighbor_valid & neighbor_ready;
assign fetch_on_push = (current_state == PROCESS_NEIGHBOR) &&
                       !(|remaining_candidates) && !(expand_done || expand_done_reg);

//Issue only for a fresh group or for lanes still waiting on a bank.
//The queue is idle again by the next CHECK_NEIGHBOR or PICK_NEXT.
assign fresh_group = discard_batch || fetch_on_push || (batch_lanes == 0);
assign issue_group = (current_state == READ_NEIGHBOR && (!move_to_check || discard_batch)) ||
                     (current_state == WAIT_DEQUEUE && queue_done) || fetch_on_push;

//Start reading the next batch speculatively once move_to_check is high
//instead of waiting on discard_batch from the RAM outputs, which breaks
//the RAM to RAM timing path. Two of the conditions was recommended by AI.
assign read_valid_weight = neighbor_valid &
    ({NUM_LANES{current_state == READ_NEIGHBOR}} &
     (~lane_read_issued | {NUM_LANES{move_to_check}}) |
     {NUM_LANES{(current_state == WAIT_DEQUEUE && queue_done) || fetch_on_push}});
assign read_valid_state = (current_state == IDLE) ? NUM_LANES'(1) : read_valid_weight;

//Only accept the next batch from the expander if we actually need it;
//otherwise keep the expander stalled while we go process the current batch.
//One of the conditions was recommended by AI.
assign neighbor_ready = read_ready_weight & read_ready_state & {NUM_LANES{issue_group}};

vertex_state_dual #(
    .NUM_VERTICES(NUM_VERTICES),
    .DISTANCE_BITS(DISTANCE_BITS),
    .NUM_BANKS(NUM_BANKS),
    .NUM_LANES(NUM_LANES)
) vertex_state_ram (
    .clk(clk),
    .write_valid(write_valid_state),
    .write_addr(ram_write_addr),
    .read_addr(vertex_read_addr),
    .read_valid(read_valid_state),
    .vertex_write(vertex_write),
    .read_ready(read_ready_state),
    .read_data_valid(read_data_valid_state),
    .vertex_read(vertex_read),
    .write_ready(write_ready_state)
);

vertex_weight_ram_dual #(
    .NUM_VERTICES(NUM_VERTICES),
    .WEIGHT_VALUE_BITS(WEIGHT_VALUE_BITS),
    .WEIGHT_ID_BITS(WEIGHT_ID_BITS),
    .NUM_BANKS(NUM_BANKS),
    .NUM_LANES(NUM_LANES)
) weight_ram (
    .clk(clk),
    .write_en(weight_write_en),
    .can_enter_in(can_enter_in),
    .write_addr(ram_addr(weight_write_addr)),
    .read_addr(internal_vertex_read_addr),
    .weight_write_value(weight_write_value),
    .weight_write_id(weight_write_id),
    .read_valid(read_valid_weight),
    .weight_read_id(current_weight_id),
    .weight_read_value(current_weight_value),
    .can_enter_out(can_enter_out),
    .read_ready(read_ready_weight),
    .read_data_valid(read_data_valid_weight)
);

seed_ram #(
    .NUM_VERTICES(NUM_VERTICES),
    .MAX_SEEDS(MAX_SEEDS)
) seed_ram (
    .clk(clk),
    .write_en(seed_write_en),
    .write_addr(seed_write_addr),
    .write_vertex(seed_write_vertex),
    .read_addr(seed_read_addr),
    .read_vertex(seed_read_vertex)
);
queue_system #(
    .NUM_FIFO(NUM_FIFO),
    .NUM_VERTICES(NUM_VERTICES),
    .DISTANCE_BITS(DISTANCE_BITS)
) queue(
    .clk(clk),
    .rst_n(rst_n),

    .enq_valid(enq_valid),
    .enq_fifo(enq_fifo),
    .enq_vertex(enq_vertex),
    .enq_distance(enq_distance),

    .deq_valid(deq_valid),
    .deq_fifo(selected_fifo),

    .busy(queue_busy),
    .done(queue_done),

    .selected_fifo(selected_fifo),
    .vertex_out(vertex_out),
    .distance_out(distance_out),
    .valid_out(valid_out)
);

neighbor_expander_dual #(
    .NUM_VERTICES(NUM_VERTICES),
    .MAX_DEGREE(MAX_DEGREE),
    .NUM_LANES(NUM_LANES),
    .ADJ_FILE(ADJ_FILE),
    .DEGREE_FILE(DEGREE_FILE)
) expander (
    .clk(clk),
    .rst_n(rst_n),
    .start(expand_start),
    .vertex_in(vertex_out),
    .neighbor_ready(neighbor_ready),
    .neighbor_valid(neighbor_valid),
    .busy(expand_busy),
    .done(expand_done),
    .neighbor_out(neighbor_out)
);

generate
    for (genvar lane=0; lane < NUM_LANES; lane++) begin
        assign ram_write_addr[lane] = ram_addr(write_addr[lane]);
        assign internal_vertex_read_addr[lane] = ram_addr(neighbor_out[lane]);
        assign vertex_read_addr[lane] = (current_state == IDLE) ? 
            ram_addr(external_vertex_read_addr[lane]) : internal_vertex_read_addr[lane];
        assign vertex_discovered[lane] = vertex_read[lane].discovered;
        assign vertex_distance[lane] =  vertex_read[lane].distance;
        assign vertex_parent[lane] = vertex_read[lane].parent;
    end

endgenerate

//Keep overflow checking and lane selection off the RAM write path.
//Schedule the accepted neighbor write for the next edge. Until the next
//pop we only read other IDs in this row.
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        commit_valid <= 1'b0;
    else
        commit_valid <= (current_state == PROCESS_NEIGHBOR) && enq_valid;
end

always_ff @(posedge clk) begin
    commit_addr <= enq_vertex;
    commit_data <= '{discovered: 1'b1, distance: enq_distance, parent: vertex_id};
end

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_state <= IDLE;
        vertex_id <= '0;
        clear_addr <= '0;
        seed_index <= '0;
        seed_count_reg <= '0;
        expand_done_reg <= 1'b0;
        batch_lanes <= '0;
        for (int i = 0; i < NUM_LANES; i++) begin
            neighbor_id[i] <= '0;
            lane_read_issued[i] <= 1'b0;
            extended_distance[i] <= '0;
        end
    end 
    else begin
        current_state <= next_state;
        if (current_state == IDLE && start) begin
            clear_addr <= '0;
            seed_index <= '0;
            seed_count_reg <= seed_count;
        end 
        else if (current_state == CLEAR_STATE) begin
            if (init_done)
                clear_addr <= '0;
            else
                clear_addr <= clear_addr + VERTEX_BITS'(CLEAR_WIDTH);
        end
        else if(current_state == SEED_SOURCE) begin
            // Capture the seed here because the synchronous RAM
            // output becomes valid after the READ_SEED clock edge.
            vertex_id <= seed_read_vertex;
        end
        else if (current_state == READ_NEIGHBOR || issue_group) begin
            if (fresh_group) begin
                //Which lanes have neighbors from the current batch that have not been looked at?
                batch_lanes <= neighbor_valid;
                //Which lanes had their read requests accepted for this batch?
                lane_read_issued <= accepted_lanes;
            end
            else begin
                lane_read_issued <= lane_read_issued | accepted_lanes;
            end
            for (int lane = 0; lane < NUM_LANES; lane++) begin
                if (neighbor_valid[lane] && neighbor_ready[lane]) begin
                    neighbor_id[lane] <= neighbor_out[lane];
                end
                if(read_data_valid_state[lane])
                    vertex_reg[lane] <= vertex_read[lane];
                if(read_data_valid_weight[lane]) begin
                    weight_value_reg[lane] <= current_weight_value[lane];
                    weight_id_reg[lane] <= current_weight_id[lane];
                    can_enter_reg[lane] <= can_enter_out[lane];
                end
            end
        end
        else if (current_state == CHECK_NEIGHBOR) begin
            for (int lane = 0; lane < NUM_LANES; lane++) begin
                if (batch_lanes[lane])
                    extended_distance[lane] <=
                        {1'b0, current_distance} +
                        {1'b0, weight_value_reg[lane]};
            end
            if (next_state == READ_NEIGHBOR) begin
                batch_lanes <= '0;
                lane_read_issued <= '0;
            end
            selected_lane <= found_lane;
        end
        else if (current_state == WAIT_NEIGHBOR_ENQUEUE) begin
            if(queue_done) begin
                batch_lanes <= '0;
                lane_read_issued <= '0;
            end
        end
        else if (current_state == PROCESS_NEIGHBOR) begin
            //fetch_on_push takes the issue_group branch above instead
            batch_lanes[selected_lane] <= 1'b0;
        end
        else if (current_state == WAIT_SOURCE_ENQUEUE) begin
            if (queue_done && seed_index < seed_count_reg - 1) begin
                seed_index <= seed_index + 1;
            end
        end
        if (deq_valid) begin
            expand_done_reg <= 1'b0;
            vertex_id        <= vertex_out;
            current_distance <= distance_out;
        end

        if(expand_done) 
            expand_done_reg <= 1'b1;
        if(expand_start)
            expand_done_reg <= 1'b0;
    end
end

always_comb begin
    for (int lane = 0; lane < NUM_LANES; lane++) begin
        //Start with the saved results.
        lane_discovered[lane] = vertex_reg[lane].discovered;
        lane_can_enter[lane] = can_enter_reg[lane];

        //Only use new RAM data in READ_NEIGHBOR so CHECK_NEIGHBOR sticks to the
        //saved registers and ignores any canceled read.
        if (current_state == READ_NEIGHBOR && read_data_valid_state[lane])
            lane_discovered[lane] = vertex_read[lane].discovered;

        if (current_state == READ_NEIGHBOR && read_data_valid_weight[lane])
            lane_can_enter[lane] = can_enter_out[lane];

        //Which neighbors are undiscovered and eligible to enter?
        candidate_lanes[lane] = batch_lanes[lane] &&
                                !lane_discovered[lane] &&
                                lane_can_enter[lane];
    end
end

always_comb begin
    for (int lane = 0; lane < NUM_LANES; lane++) begin
        remaining_candidates[lane] =
            batch_lanes[lane] &&
            !vertex_reg[lane].discovered &&
            can_enter_reg[lane];
    end

    remaining_candidates[selected_lane] = 1'b0;
end

always_comb begin
    next_state = current_state;

    enq_valid = 1'b0; 
    deq_valid = 1'b0;
    enq_fifo = '0;
    enq_vertex = '0;
    enq_distance = '1;
    found_neighbor = 1'b0;
    found_lane = '0;

    for (int lane = 0; lane < NUM_LANES; lane++) begin
        write_valid_state[lane] = 1'b0;
        write_addr[lane] = clear_addr;
        vertex_write[lane] = vertex_init;
    end

    if (commit_valid) begin
        write_valid_state[0] = 1'b1;
        write_addr[0] = commit_addr;
        vertex_write[0] = commit_data;
    end

    case (current_state)

        IDLE: begin
            if (start) begin
                next_state = CLEAR_STATE;
            end
            else begin
                next_state = IDLE;
            end
        end

        CLEAR_STATE: begin
            //Clear one vertex per cycle using lane 0.
            //clear_addr advances by one; other write lanes stay disabled.
            for (int lane = 0; lane < CLEAR_WIDTH; lane++) begin
                write_valid_state[lane] = (int'(clear_addr) + lane < NUM_VERTICES);
                write_addr[lane] = clear_addr + VERTEX_BITS'(lane);
            end
            if (init_done)
                next_state = (seed_count_reg == 0) ? DONE : READ_SEED;
            else
                next_state = CLEAR_STATE;
        end

        READ_SEED: begin
            next_state = SEED_SOURCE;
        end

        SEED_SOURCE: begin
            //The seed RAM supplies one seed at a time,
            //so only one lane is needed to initialize its state.
            write_valid_state[0] = 1'b1;
            write_addr[0] = seed_read_vertex;
            vertex_write[0] = vertex_seed;

            next_state = ENQUEUE_SOURCE;
        end

        READ_NEIGHBOR: begin
            if (move_to_check && (|candidate_lanes)) begin
                next_state = CHECK_NEIGHBOR;
            end
            else if ((expand_done || expand_done_reg) &&
                    ((batch_lanes == 0) || discard_batch)) begin
                //The current vertex is done and the queue already has a settled next 
                //minimum ready. Instead of spending a cycle walking into PICK_NEXT, 
                //the core asserts deq_valid = 1'b1  and jumps straight to WAIT_DEQUEUE.
                if (!queue_busy && valid_out) begin
                    deq_valid = 1'b1;
                    next_state = WAIT_DEQUEUE;
                end
                else
                    next_state = PICK_NEXT;
            end
        end

        WAIT_DEQUEUE: begin
            if (queue_done)
                next_state = READ_NEIGHBOR;
        end

        CHECK_NEIGHBOR: begin
            for(int lane = 0; lane < NUM_LANES; lane++) begin
                if (candidate_lanes[lane] && !found_neighbor) begin
                    found_neighbor = 1'b1;
                    found_lane = lane;
                    if (!queue_busy || queue_done)
                        next_state = PROCESS_NEIGHBOR;
                end
            end
            if(!found_neighbor) begin
                next_state = READ_NEIGHBOR;
            end
        end
        PROCESS_NEIGHBOR: begin
            //Commit and enqueue unless the distance overflowed
            if (extended_distance[selected_lane] < {1'b0, INFINITE_DISTANCE}) begin
                enq_valid = 1'b1;
                enq_fifo = weight_id_reg[selected_lane];
                enq_vertex = neighbor_id[selected_lane];
                enq_distance = extended_distance[selected_lane][DISTANCE_BITS-1:0];
            end

            //Overlap the next batch fetch if this was the last candidate. This part was 
            //recommended by AI
            if (fetch_on_push)
                next_state = READ_NEIGHBOR;
            else if (extended_distance[selected_lane] >= {1'b0, INFINITE_DISTANCE} || |remaining_candidates)
                next_state = CHECK_NEIGHBOR;
            else
                next_state = WAIT_NEIGHBOR_ENQUEUE;
        end

        WAIT_NEIGHBOR_ENQUEUE: begin
            if (queue_done) begin
                next_state = PICK_NEXT;
            end
        end
        

        ENQUEUE_SOURCE: begin
            if (queue_busy == 0) begin
                enq_valid = 1'b1;
                enq_vertex   = vertex_id;
                enq_distance = '0;
                next_state = WAIT_SOURCE_ENQUEUE;
            end
        end

        WAIT_SOURCE_ENQUEUE: begin
            if (queue_done) begin
                if (seed_index == seed_count_reg - 1) begin
                    next_state = PICK_NEXT;
                end
                else begin
                    next_state = READ_SEED;
                end
            end
        end

        PICK_NEXT: begin
            if(!queue_busy) begin
                if(valid_out) begin
                    deq_valid = 1'b1;
                    next_state = WAIT_DEQUEUE;
                end
                else
                    next_state = DONE;
            end
        end

        DONE: begin
            next_state = IDLE;
        end

        default: begin
            next_state = IDLE;
        end

    endcase
end

endmodule
