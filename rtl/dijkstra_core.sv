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
    input logic [VERTEX_BITS-1:0] external_vertex_read_addr,
    output logic done,
    output logic [DISTANCE_BITS-1:0] vertex_distance,
    output logic [VERTEX_BITS-1:0] vertex_parent,
    output logic vertex_discovered
);

typedef enum logic [3:0] {
    IDLE,
    CLEAR_STATE,
    READ_SEED,
    SEED_SOURCE,
    START_EXPANSION,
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

logic write_en;
logic init_done;
logic [VERTEX_BITS-1:0] write_addr;
vertex_state_t vertex_write;
vertex_state_t vertex_read;

logic [VERTEX_BITS-1:0] vertex_id;
logic [VERTEX_BITS-1:0] clear_addr;
logic [DISTANCE_BITS-1:0] current_distance;
logic [DISTANCE_BITS:0] extended_distance;

logic [VERTEX_BITS-1:0] neighbor_out;
logic [VERTEX_BITS-1:0] neighbor_id;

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

logic [WEIGHT_VALUE_BITS-1:0] current_weight_value;
logic [WEIGHT_ID_BITS-1:0] current_weight_id;

logic expand_start, expand_busy, expand_done;
logic neighbor_valid, neighbor_ready;

logic [SEED_BITS-1:0] seed_read_addr;
logic [VERTEX_BITS-1:0] seed_read_vertex;
logic [SEED_COUNT_BITS-1:0] seed_index;
logic [SEED_COUNT_BITS-1:0] seed_count_reg;

logic can_enter_out;
logic expand_done_reg;
logic [VERTEX_BITS-1:0] internal_vertex_read_addr;
logic [VERTEX_BITS-1:0] vertex_read_addr;

localparam logic [STATE_BITS-1:0] vertex_init = {1'b0, INFINITE_DISTANCE, {VERTEX_BITS{1'b1}}};
localparam logic [STATE_BITS-1:0] vertex_seed = {1'b1, {DISTANCE_BITS{1'b0}}, {VERTEX_BITS{1'b1}}};

assign init_done = (clear_addr == NUM_VERTICES - 1) && current_state == CLEAR_STATE;
assign done = (current_state == DONE);
assign expand_start = (current_state == START_EXPANSION) && !expand_busy;
assign seed_read_addr = SEED_BITS'(seed_index);
assign internal_vertex_read_addr = (neighbor_ready && neighbor_valid) ? neighbor_out : neighbor_id;
assign vertex_read_addr = (current_state == IDLE) ? external_vertex_read_addr : internal_vertex_read_addr;
assign vertex_discovered = vertex_read.discovered;
assign vertex_distance =  vertex_read.distance;
assign vertex_parent = vertex_read.parent;

vertex_state #(
    .NUM_VERTICES(NUM_VERTICES),
    .DISTANCE_BITS(DISTANCE_BITS)
) vertex_state_ram (
    .clk(clk),
    .write_en(write_en),
    .write_addr(write_addr),
    .read_addr(vertex_read_addr),
    .vertex_write(vertex_write),
    .vertex_read(vertex_read)
);

vertex_weight_ram #(
    .NUM_VERTICES(NUM_VERTICES),
    .WEIGHT_VALUE_BITS(WEIGHT_VALUE_BITS),
    .WEIGHT_ID_BITS(WEIGHT_ID_BITS)
) weight_ram (
    .clk(clk),
    .write_en(weight_write_en),
    .can_enter_in(can_enter_in),
    .write_addr(weight_write_addr),
    .read_addr(internal_vertex_read_addr),
    .weight_write_value(weight_write_value),
    .weight_write_id(weight_write_id),
    .weight_read_id(current_weight_id),
    .weight_read_value(current_weight_value),
    .can_enter_out(can_enter_out)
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

neighbor_expander #(
    .NUM_VERTICES(NUM_VERTICES),
    .MAX_DEGREE(MAX_DEGREE),
    .ADJ_FILE(ADJ_FILE),
    .DEGREE_FILE(DEGREE_FILE)
) expander (
    .clk(clk),
    .rst_n(rst_n),
    .start(expand_start),
    .vertex_in(vertex_id),
    .neighbor_ready(neighbor_ready),
    .neighbor_valid(neighbor_valid),
    .busy(expand_busy),
    .done(expand_done),
    .neighbor_out(neighbor_out)
);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_state <= IDLE;
        vertex_id <= '0;
        clear_addr <= '0;
        seed_index <= '0;
        seed_count_reg <= '0;
        expand_done_reg <= 1'b0;
        neighbor_id <= '0;
        extended_distance <= '0;
    end else begin
        current_state <= next_state;
        if (current_state == IDLE && start) begin
            clear_addr <= '0;
            seed_index <= '0;
            seed_count_reg <= seed_count;
        end 
        else if (current_state == CLEAR_STATE) begin
            if (clear_addr == NUM_VERTICES - 1)
                clear_addr <= '0;
            else
                clear_addr <= clear_addr + 1;
        end
        else if(current_state == SEED_SOURCE) begin
            // Capture the seed here because the synchronous RAM
            // output becomes valid after the READ_SEED clock edge.
            vertex_id <= seed_read_vertex;
        end
        else if (current_state == CHECK_NEIGHBOR)
            extended_distance <= {1'b0, current_distance}
                       + {1'b0, current_weight_value};
        else if (current_state == WAIT_SOURCE_ENQUEUE) begin
            if (queue_done && seed_index < seed_count_reg - 1) begin
                seed_index <= seed_index + 1;
            end
        end
        else if (current_state == PICK_NEXT && deq_valid) begin
            expand_done_reg <= 1'b0;
            vertex_id        <= vertex_out;
            current_distance <= distance_out;
        end

        if(expand_done) 
            expand_done_reg <= 1'b1;
        if(expand_start)
            expand_done_reg <= 1'b0;

        if(neighbor_ready && neighbor_valid)
            neighbor_id <= neighbor_out;
    end
end

always_comb begin
    next_state = current_state;
    write_addr = clear_addr;
    vertex_write = vertex_init;
    write_en = 1'b0;
    enq_valid = 1'b0; 
    deq_valid = 1'b0;
    enq_fifo = '0;
    enq_vertex = '0;
    enq_distance = '1;
    neighbor_ready = 1'b0;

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
            write_en = 1'b1;
            if (init_done)
                next_state = READ_SEED;
            else
                next_state = CLEAR_STATE;
        end

        READ_SEED: begin
            next_state = SEED_SOURCE;
        end

        SEED_SOURCE: begin
            write_en = 1'b1;
            write_addr = seed_read_vertex;
            vertex_write = vertex_seed;

            next_state = ENQUEUE_SOURCE;
        end

        START_EXPANSION: begin
            if (expand_start)
                next_state = READ_NEIGHBOR;
        end

        READ_NEIGHBOR: begin
            if(expand_done || expand_done_reg)
                next_state = PICK_NEXT;
            else if (neighbor_valid) begin
                next_state = CHECK_NEIGHBOR;
                neighbor_ready = 1'b1;
            end
        end

        CHECK_NEIGHBOR: begin
            if (!vertex_read.discovered && can_enter_out) begin
                if (!queue_busy)
                    next_state = PROCESS_NEIGHBOR;
            end
            else begin
                if (neighbor_valid) begin
                    next_state = CHECK_NEIGHBOR;
                    neighbor_ready = 1'b1;
                end
                else
                    next_state = READ_NEIGHBOR;
            end
        end
        PROCESS_NEIGHBOR: begin
            if (extended_distance >= {1'b0, INFINITE_DISTANCE}) begin
                if (neighbor_valid) begin
                    next_state = CHECK_NEIGHBOR;
                    neighbor_ready = 1'b1;
                end
                else
                    next_state = READ_NEIGHBOR;
            end
            else begin
                write_en = 1'b1;
                write_addr = neighbor_id;

                vertex_write = '{
                    discovered: 1'b1,
                    distance: extended_distance[DISTANCE_BITS-1:0],
                    parent: vertex_id
                };

                enq_valid = 1'b1;
                enq_fifo = current_weight_id;
                enq_vertex = neighbor_id;
                enq_distance = vertex_write.distance;

                next_state = WAIT_NEIGHBOR_ENQUEUE;
            end
        end

        WAIT_NEIGHBOR_ENQUEUE: begin
            if (queue_done) begin
                if (neighbor_valid) begin
                    next_state = CHECK_NEIGHBOR;
                    neighbor_ready = 1'b1;
                end
                else
                    next_state = READ_NEIGHBOR;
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

        WAIT_DEQUEUE: begin
            if(queue_done)
                next_state = START_EXPANSION;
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
