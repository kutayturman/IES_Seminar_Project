module relaxation_engine_bram(
    input logic clk,
    input logic rst_n,
    input logic start,
    input logic [3:0] source,
    input logic [3:0] read_vertex,
    output logic [7:0] read_distance,
    output logic busy,
    output logic done
);

bram current_memory (
    .clk(clk),
    .read_addr(current_read_addr),
    .read_data(current_read_data),
    .write_enable(current_write_enable),
    .write_addr(current_write_addr),
    .write_data(current_write_data)
);

bram next_memory (
    .clk(clk),
    .read_addr(next_read_addr),
    .read_data(next_read_data),
    .write_enable(next_write_enable),
    .write_addr(next_write_addr),
    .write_data(next_write_data)
);

typedef enum logic [3:0] {
    IDLE,
    INIT,
    RELAX_READ,
    RELAX_UPDATE,
    CHECK,
    COMMIT_READ,
    COMMIT_WRITE,
    DONE
} state_t;

state_t state, next_state;
logic DistChanged; // Distance changed signal
logic [3:0] CommitIndex; // Index for iterating through vertices
logic [3:0] InitIndex; // Index for iterating through initial vertices

logic [3:0] current_read_addr, next_read_addr; //BRAM read address
logic [7:0] current_read_data, next_read_data; //BRAM read data

logic [3:0] current_write_addr, next_write_addr; //BRAM write address
logic [7:0] current_write_data, next_write_data; //BRAM write data

logic current_write_enable, next_write_enable; // BRAM write enable signal

logic [8:0] candidate_dist; // Candidate distance for relaxation (9 bits to handle overflow)
logic should_update; // Flag to indicate if distance should be updated

logic [3:0] source_reg;

logic [11:0] edge_rom [0:47]; // ROM for storing graph edges 
// (48 edges, each with 12 bits: 4 bits for source, 4 bits for destination, 4 bits for weight)

logic [5:0] EdgeIndex; // Index for iterating through edges

logic [11:0] edge_data;
logic [3:0] edge_source;
logic [3:0] edge_destination;
logic [3:0] edge_weight;

assign done = (state == DONE);
assign busy = (state != IDLE && state != DONE);
assign edge_data = edge_rom[EdgeIndex];
assign edge_source = edge_data[11:8];
assign edge_destination = edge_data[7:4];
assign edge_weight = edge_data[3:0];

assign candidate_dist = current_read_data + edge_weight; // Calculate candidate distance
assign should_update = ((state == RELAX_UPDATE) && (current_read_data < 8'd255) && (candidate_dist < next_read_data)); // Check if candidate distance is better

assign read_distance = current_read_data; // Output the distance for the requested vertex

initial begin
    edge_rom[0] = 12'h018; // Edge from vertex 0 to 1 with weight 8
    edge_rom[1] = 12'h108; // Edge from vertex 1 to 0 with weight 8
    edge_rom[2] = 12'h127; // Edge from vertex 1 to 2 with weight 7
    edge_rom[3] = 12'h217; // Edge from vertex 2 to 1 with weight 7
    edge_rom[4] = 12'h234; // Edge from vertex 2 to 3 with weight 4
    edge_rom[5] = 12'h324; // Edge from vertex 3 to 2 with weight 4
    edge_rom[6] = 12'h451; // Edge from vertex 4 to 5 with weight 1
    edge_rom[7] = 12'h541; // Edge from vertex 5 to 4 with weight 1
    edge_rom[8] = 12'h562; // Edge from vertex 5 to 6 with weight 2
    edge_rom[9] = 12'h652; // Edge from vertex 6 to 5 with weight 2
    edge_rom[10] = 12'h678; // Edge from vertex 6 to 7 with weight 8
    edge_rom[11] = 12'h768; // Edge from vertex 7 to 6 with weight 8
    edge_rom[12] = 12'h896; // Edge from vertex 8 to 9 with weight 6
    edge_rom[13] = 12'h986; // Edge from vertex 9 to 8 with weight 6
    edge_rom[14] = 12'h9A4; // Edge from vertex 9 to 10 with weight 4
    edge_rom[15] = 12'hA94; // Edge from vertex 10 to 9 with weight 4
    edge_rom[16] = 12'hAB2; // Edge from vertex 10 to 11 with weight 2
    edge_rom[17] = 12'hBA2; // Edge from vertex 11 to 10 with weight 2
    edge_rom[18] = 12'hCD9; // Edge from vertex 12 to 13 with weight 9
    edge_rom[19] = 12'hDC9; // Edge from vertex 13 to 12 with weight 9
    edge_rom[20] = 12'hDE3; // Edge from vertex 13 to 14 with weight 3
    edge_rom[21] = 12'hED3; // Edge from vertex 14 to 13 with weight 3
    edge_rom[22] = 12'hEF1; // Edge from vertex 14 to 15 with weight 1
    edge_rom[23] = 12'hFE1; // Edge from vertex 15 to 14 with weight 1
    edge_rom[24] = 12'h041; // Edge from vertex 0 to 4 with weight 1
    edge_rom[25] = 12'h401; // Edge from vertex 4 to 0 with weight 1
    edge_rom[26] = 12'h154; // Edge from vertex 1 to 5 with weight 4
    edge_rom[27] = 12'h514; // Edge from vertex 5 to 1 with weight 4
    edge_rom[28] = 12'h269; // Edge from vertex 2 to 6 with weight 9
    edge_rom[29] = 12'h629; // Edge from vertex 6 to 2 with weight 9
    edge_rom[30] = 12'h372; // Edge from vertex 3 to 7 with weight 2
    edge_rom[31] = 12'h732; // Edge from vertex 7 to 3 with weight 2
    edge_rom[32] = 12'h482; // Edge from vertex 4 to 8 with weight 2
    edge_rom[33] = 12'h842; // Edge from vertex 8 to 4 with weight 2
    edge_rom[34] = 12'h592; // Edge from vertex 5 to 9 with weight 2
    edge_rom[35] = 12'h952; // Edge from vertex 9 to 5 with weight 2
    edge_rom[36] = 12'h6A4; // Edge from vertex 6 to 10 with weight 4
    edge_rom[37] = 12'hA64; // Edge from vertex 10 to 6 with weight 4
    edge_rom[38] = 12'h7B7; // Edge from vertex 7 to 11 with weight 7
    edge_rom[39] = 12'hB77; // Edge from vertex 11 to 7 with weight 7
    edge_rom[40] = 12'h8C5; // Edge from vertex 8 to 12 with weight 5
    edge_rom[41] = 12'hC85; // Edge from vertex 12 to 8 with weight 5
    edge_rom[42] = 12'h9D1; // Edge from vertex 9 to 13 with weight 1
    edge_rom[43] = 12'hD91; // Edge from vertex 13 to 9 with weight 1
    edge_rom[44] = 12'hAE3; // Edge from vertex 10 to 14 with weight 3
    edge_rom[45] = 12'hEA3; // Edge from vertex 14 to 10 with weight 3
    edge_rom[46] = 12'hBF6; // Edge from vertex 11 to 15 with weight 6
    edge_rom[47] = 12'hFB6; // Edge from vertex 15 to 11 with weight 6
end

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        CommitIndex <= 0;
        InitIndex <= 0;
        source_reg <= 0;
        EdgeIndex <= 0;
        DistChanged <= 0;
    end else begin
        state <= next_state;
        if (state == IDLE && start) begin
            source_reg <= source; // Capture the source vertex on start
            CommitIndex <= 0; // Reset CommitIndex for new operation
            InitIndex <= 0; // Reset InitIndex for new operation
            EdgeIndex <= 0; // Reset edge index for new operation
            DistChanged <= 0; // Reset distance changed flag
        end

        if (state == INIT) begin
            InitIndex <= InitIndex + 1; // Increment InitIndex for next initial vertex
        end

        if (state == RELAX_UPDATE) begin
            if (should_update) begin
                DistChanged <= 1'd1;
            end

            if (EdgeIndex == 6'd47) begin
                EdgeIndex <= 6'd0;
            end
            else begin
                EdgeIndex <= EdgeIndex + 1'b1;
            end
        end
        if (state == COMMIT_WRITE) begin
            if (CommitIndex == 4'd15) begin
                CommitIndex <= 4'd0; // Reset CommitIndex after committing all vertices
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
    next_read_addr = 4'd0;
    current_write_addr = 4'd0;
    next_write_addr = 4'd0;
    current_write_data = 8'd0;
    next_write_data = 8'd0;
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
            if (InitIndex == 4'd15) begin
                next_state = RELAX_READ; // All vertices initialized
            end else begin
                next_state = INIT; // Still initializing
            end

            current_write_enable = 1'b1; // Enable writing to BRAM during initialization
            next_write_enable = 1'b1; // Enable writing to BRAM during initialization

            current_write_addr = InitIndex; // Set write address to current InitIndex
            next_write_addr = InitIndex; // Set write address to current InitIndex

            if (InitIndex == source_reg) begin
                current_write_data = 8'd0; // Distance to source is 0
                next_write_data = 8'd0; // Distance to source is 0
            end else begin
                current_write_data = 8'd255; // Initialize other vertices to infinity (255)
                next_write_data = 8'd255; // Initialize other vertices to infinity (255)
            end
        end
        RELAX_READ: begin
            current_read_addr = edge_source;
            next_read_addr = edge_destination;
            next_state = RELAX_UPDATE;
        end
        RELAX_UPDATE: begin
            if (should_update) begin
                next_write_enable = 1;
                next_write_addr = edge_destination;
                next_write_data = candidate_dist[7:0];
            end

            if (EdgeIndex == 6'd47) begin
                next_state = CHECK;
            end
            else begin
                next_state = RELAX_READ;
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
            if (CommitIndex == 4'd15) begin
                next_state = RELAX_READ; // All vertices committed, go back to relaxation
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