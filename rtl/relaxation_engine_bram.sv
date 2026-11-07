module relaxation_engine_bram #(
    parameter int NUM_VERTICES = 1440,
    parameter int NUM_EDGES    = 15232,
    parameter int DIST_W       = 11,
    parameter int WEIGHT_W     = 4,

    parameter int VERTEX_W = $clog2(NUM_VERTICES), // 11 bits for vertex index (0-1439)
    parameter int EDGE_W   = $clog2(NUM_EDGES), // 14 bits for edge index (0-15231)
    parameter int EDGE_DATA_W = 2*VERTEX_W + WEIGHT_W // 16 bits for edge data (8 bits source, 8 bits destination, 4 bits weight)
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [VERTEX_W-1:0] source,
    input  logic [VERTEX_W-1:0] read_vertex,
    output logic [DIST_W-1:0] read_distance,
    output logic busy,
    output logic done
);


bram #(
    .DEPTH(NUM_VERTICES),
    .DATA_W(DIST_W),
    .ADDR_W(VERTEX_W)
) current_memory (
    .clk(clk),
    .read_addr(current_read_addr),
    .read_data(current_read_data),
    .write_enable(current_write_enable),
    .write_addr(current_write_addr),
    .write_data(current_write_data)
);

bram #(
    .DEPTH(NUM_VERTICES),
    .DATA_W(DIST_W),
    .ADDR_W(VERTEX_W)
) next_memory (
    .clk(clk),
    .read_addr(next_read_addr),
    .read_data(next_read_data),
    .write_enable(next_write_enable),
    .write_addr(next_write_addr),
    .write_data(next_write_data)
);

rom #(
    .DEPTH(NUM_EDGES),
    .DATA_W(EDGE_DATA_W),
    .ADDR_W(EDGE_W)
) edge_rom (
    .clk(clk),
    .read_addr(rom_addr),
    .read_data(edge_data)
);


typedef enum logic [3:0] {
    IDLE,
    INIT,
    RELAX_READ_ROM,
    RELAX_READ_BRAM,
    RELAX_UPDATE,
    CHECK,
    COMMIT_READ,
    COMMIT_WRITE,
    DONE
} state_t;

state_t state, next_state;
logic DistChanged; // Distance changed signal
logic [VERTEX_W-1:0] CommitIndex; // Index for iterating through vertices
logic [VERTEX_W-1:0] InitIndex; // Index for iterating through initial vertices

logic [VERTEX_W-1:0] current_read_addr, next_read_addr; //BRAM read address
logic [DIST_W-1:0] current_read_data, next_read_data; //BRAM read data

logic [VERTEX_W-1:0] current_write_addr, next_write_addr; //BRAM write address
logic [DIST_W-1:0] current_write_data, next_write_data; //BRAM write data

logic current_write_enable, next_write_enable; // BRAM write enable signal

logic [DIST_W:0] candidate_dist; // Candidate distance for relaxation (9 bits to handle overflow)
logic should_update; // Flag to indicate if distance should be updated

logic [VERTEX_W-1:0] source_reg;

logic [EDGE_W-1:0] edge_index; // Index for iterating through edges
logic [EDGE_W-1:0] rom_addr; // Output from the ROM for the current edge

logic [EDGE_DATA_W-1:0] edge_data;
logic [VERTEX_W-1:0] edge_source;
logic [VERTEX_W-1:0] edge_destination;
logic [WEIGHT_W-1:0] edge_weight;

assign done = (state == DONE);
assign busy = (state != IDLE && state != DONE);
assign edge_source = edge_data[EDGE_DATA_W-1:EDGE_DATA_W-VERTEX_W];
assign edge_destination = edge_data[EDGE_DATA_W-VERTEX_W-1:EDGE_DATA_W-2*VERTEX_W];
assign edge_weight = edge_data[WEIGHT_W-1:0];

assign candidate_dist = current_read_data + edge_weight; // Calculate candidate distance
assign should_update = ((state == RELAX_UPDATE) && (current_read_data != '1) && (candidate_dist < next_read_data)); // Check if candidate distance is better

assign read_distance = current_read_data; // Output the distance for the requested vertex

assign rom_addr = (state == RELAX_UPDATE && edge_index < NUM_EDGES -1) ? edge_index + 1'b1 : edge_index; // ROM address is the current edge index

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        CommitIndex <= '0;
        InitIndex <= '0;
        source_reg <= '0;
        edge_index <= '0;
        DistChanged <= 1'd0;
    end else begin
        state <= next_state;
        if (state == IDLE && start) begin
            source_reg <= source; // Capture the source vertex on start
            CommitIndex <= 0; // Reset CommitIndex for new operation
            InitIndex <= '0; // Reset InitIndex for new operation
            edge_index <= '0; // Reset edge index for new operation
            DistChanged <= 1'd0; // Reset distance changed flag
        end

        if (state == INIT) begin
            InitIndex <= InitIndex + 1; // Increment InitIndex for next initial vertex
        end

        if (state == RELAX_UPDATE) begin
            if (should_update) begin
                DistChanged <= 1'd1;
            end

            if (edge_index == NUM_EDGES - 1) begin
                edge_index <= '0;
            end
            else begin
                edge_index <= edge_index + 1'b1;
            end
        end
        if (state == COMMIT_WRITE) begin
            if (CommitIndex == NUM_VERTICES - 1) begin
                CommitIndex <= '0; // Reset CommitIndex after committing all vertices
                DistChanged <= 1'd0; // Reset distance changed flag for next iteration
            end else begin
                CommitIndex <= CommitIndex + 1; // Increment CommitIndex for next vertex
            end
        end

    end
end

always_comb begin
    // Default assignments
    next_state = state; // Default to current state
    current_write_enable = 1'b0; // Disable writing to BRAM
    next_write_enable = 1'b0; // Disable writing to BRAM
    current_read_addr = read_vertex;
    next_read_addr = '0;
    current_write_addr = '0;
    next_write_addr = '0;
    current_write_data = '0;
    next_write_data = '0;
    case (state)
        IDLE: begin
            if (start) begin
                next_state = INIT;
            end
            else begin
                next_state = IDLE;
            end
        end
        INIT: begin
            if (InitIndex == NUM_VERTICES - 1) begin
                next_state = RELAX_READ_ROM; // All vertices initialized
            end else begin
                next_state = INIT; // Still initializing
            end

            current_write_enable = 1'b1; // Enable writing to BRAM during initialization
            next_write_enable = 1'b1; // Enable writing to BRAM during initialization

            current_write_addr = InitIndex; // Set write address to current InitIndex
            next_write_addr = InitIndex; // Set write address to current InitIndex

            if (InitIndex == source_reg) begin
                current_write_data = '0; // Distance to source is 0
                next_write_data = '0; // Distance to source is 0
            end else begin
                current_write_data = '1; // Initialize other vertices to infinity 
                next_write_data = '1; // Initialize other vertices to infinity
            end
        end
        RELAX_READ_ROM: begin
            next_state = RELAX_READ_BRAM;
        end
        RELAX_READ_BRAM: begin
            current_read_addr = edge_source;
            next_read_addr = edge_destination;
            next_state = RELAX_UPDATE;
        end
        RELAX_UPDATE: begin
            if (should_update) begin
                next_write_enable = 1'b1;
                next_write_addr = edge_destination;
                next_write_data = candidate_dist[DIST_W-1:0];
            end

            if (edge_index == NUM_EDGES - 1) begin
                next_state = CHECK;
            end
            else begin
                next_state = RELAX_READ_BRAM; // Continue relaxing edges
            end
        end
        CHECK: begin
            // Check if all vertices have been processed
            if (!DistChanged) begin
                next_state = DONE;
            end else begin
                next_state = COMMIT_READ; // Continue committing if not done
            end
        end
        COMMIT_READ: begin
            next_read_addr = CommitIndex; // Read the next vertex to commit
            next_state = COMMIT_WRITE; // Continue committing
        end
        COMMIT_WRITE: begin
            current_write_enable = 1'b1; // Enable writing to BRAM during commit
            current_write_addr = CommitIndex; // Set write address to current CommitIndex
            current_write_data = next_read_data; // Write the updated distance to BRAM
            if (CommitIndex == NUM_VERTICES - 1) begin
                next_state = RELAX_READ_ROM; // All vertices committed, go back to relaxation
            end else begin
                next_state = COMMIT_READ; // Continue committing
            end
        end
        DONE: begin
            next_state = IDLE; // Return to IDLE after completion
        end
        default: begin
            next_state = IDLE; // Default case
            current_write_enable = 1'b0; // Disable writing to BRAM
            next_write_enable = 1'b0; // Disable writing to BRAM
        end
    endcase
end

endmodule