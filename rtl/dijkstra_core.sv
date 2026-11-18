module dijkstra_core #(
    parameter int NUM_VERTICES = 1440,
    parameter int MAX_DEGREE = 11,
    parameter string ADJ_FILE = "adjacency1440.mem",
    parameter string DEGREE_FILE = "degree1440.mem",
    parameter int DISTANCE_BITS = 32,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1),
    localparam int SLOT_BITS = $clog2(MAX_DEGREE),
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS
)(
    input logic clk,
    input logic rst_n,
    input logic start,
    input logic [VERTEX_BITS-1:0] source_vertex,
    output logic done
);

typedef enum logic [2:0] {
    IDLE,
    CLEAR_STATE,
    SEED_SOURCE,
    READ_DEGREE,
    READ_NEIGHBOR,
    VISIT_NEIGHBOR,
    CHECK_NEIGHBOR,
    DONE
} state_t;

typedef struct packed {
    logic discovered;
    logic [DISTANCE_BITS-1:0] distance;
    logic [VERTEX_BITS-1:0] parent; // Parent vertex ID, 2047 is no parent
} vertex_state_t;

state_t current_state, next_state;

logic write_en;
logic init_done;
logic [VERTEX_BITS-1:0] write_addr;
vertex_state_t vertex_write;
vertex_state_t vertex_read;

logic [VERTEX_BITS-1:0] vertex_id;
logic [VERTEX_BITS-1:0] clear_addr;

logic [SLOT_BITS-1:0] slot_counter;
logic [VERTEX_BITS-1:0] neighbor_out;
logic [VERTEX_BITS-1:0] neighbor_id;
logic [DEGREE_W-1:0] degree_out;
logic last_slot;

localparam logic [STATE_BITS-1:0] vertex_init = {1'b0, {DISTANCE_BITS{1'b1}}, {VERTEX_BITS{1'b1}}};
localparam logic [STATE_BITS-1:0] vertex_seed = {1'b1, {DISTANCE_BITS{1'b0}}, {VERTEX_BITS{1'b1}}};

assign init_done = (clear_addr == NUM_VERTICES - 1) && current_state == CLEAR_STATE;
assign done = (current_state == DONE);
assign last_slot = (slot_counter == degree_out - 1'b1);

vertex_state #(
    .NUM_VERTICES(NUM_VERTICES),
    .DISTANCE_BITS(DISTANCE_BITS)
) vertex_state_ram (
    .clk(clk),
    .write_en(write_en),
    .write_addr(write_addr),
    .read_addr(neighbor_out),
    .vertex_write(vertex_write),
    .vertex_read(vertex_read)
);
adjacency_degree_rom #(
    .NUM_VERTICES(NUM_VERTICES),  
    .MAX_DEGREE(MAX_DEGREE),
    .ADJ_FILE(ADJ_FILE),
    .DEGREE_FILE(DEGREE_FILE)
) adj_deg_rom(
    .clk(clk),
    .vertex_in(vertex_id),
    .slot_in(slot_counter),
    .neighbor_out(neighbor_out),
    .degree_out(degree_out)
);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_state <= IDLE;
        vertex_id <= '0;
        clear_addr <= '0;
        slot_counter <= '0;
    end else begin
        current_state <= next_state;
        if (current_state == IDLE && start) begin
            clear_addr <= '0;
            slot_counter <= '0;
            vertex_id <= source_vertex;
        end 
        else if (current_state == CLEAR_STATE) begin
            if (clear_addr == NUM_VERTICES - 1)
                clear_addr <= '0;
            else
                clear_addr <= clear_addr + 1;
        end
        else if (current_state == VISIT_NEIGHBOR) begin
            neighbor_id <= neighbor_out;
        end
        else if (current_state == CHECK_NEIGHBOR) begin
            if (last_slot)
                slot_counter <= '0;
            else 
                slot_counter <= slot_counter + 1;
        end
    end
end

always_comb begin
    next_state   = current_state;
    write_addr   = clear_addr;
    vertex_write = vertex_init;
    write_en     = 1'b0;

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
                next_state = SEED_SOURCE;
            else
                next_state = CLEAR_STATE;
        end

        SEED_SOURCE: begin
            write_en = 1'b1;
            write_addr   = vertex_id;
            vertex_write = vertex_seed;

            next_state = READ_DEGREE;
        end

        READ_DEGREE: begin
            if (degree_out == 0)
                next_state = DONE;
            else
                next_state = READ_NEIGHBOR;
        end

        READ_NEIGHBOR: begin
            next_state = VISIT_NEIGHBOR;
        end

        VISIT_NEIGHBOR: begin
            next_state = CHECK_NEIGHBOR;
        end

        CHECK_NEIGHBOR: begin
            if (!vertex_read.discovered) begin
                write_en = 1'b1;
                write_addr = neighbor_id;

                vertex_write = '{
                    discovered: 1'b1,
                    distance: DISTANCE_BITS'(1),
                    parent: vertex_id
                };
            end

            if (last_slot)
                next_state = DONE;
            else
                next_state = READ_NEIGHBOR;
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