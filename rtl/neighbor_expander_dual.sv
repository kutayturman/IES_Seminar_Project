module neighbor_expander_dual #(
    parameter int NUM_VERTICES = 1440,
    parameter int MAX_DEGREE = 11,
    parameter int NUM_LANES = 2,
    parameter string ADJ_FILE    = "adjacency1440.mem",
    parameter string DEGREE_FILE = "degree1440.mem",
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1),
    localparam int SLOT_BITS = $clog2(MAX_DEGREE + 1),
    localparam int ADJ_ADDR_BITS = $clog2(MAX_DEGREE * NUM_VERTICES)
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [VERTEX_BITS-1:0] vertex_in,
    input  logic [NUM_LANES-1:0] neighbor_ready,
    output logic [NUM_LANES-1:0] neighbor_valid,
    output logic busy,
    output logic done,
    output logic [NUM_LANES-1:0][VERTEX_BITS-1:0] neighbor_out
);

logic [VERTEX_BITS-1:0] vertex_reg;
logic [NUM_LANES-1:0][SLOT_BITS-1:0] slot_counter;

logic [VERTEX_BITS-1:0] rom_vertex_in;
logic [NUM_LANES-1:0][ADJ_ADDR_BITS-1:0] rom_adj_addr;
logic [NUM_LANES-1:0][VERTEX_BITS-1:0] rom_neighbor_out;
logic [DEGREE_W-1:0] rom_degree_out;

logic [NUM_LANES-1:0] advance_to_next_neighbor;
logic no_neighbor;
logic [NUM_LANES-1:0] lane_finished;

logic [DEGREE_W-1:0] degree_reg;
logic [NUM_LANES-1:0][ADJ_ADDR_BITS-1:0] adj_addr_reg;
logic [NUM_LANES-1:0][ADJ_ADDR_BITS-1:0] next_adj_addr_reg;

typedef enum logic [1:0] {
    IDLE,
    OUTPUT,
    LOAD_DEGREE,
    DONE
} state_t;

adjacency_degree_rom_dual #(
    .NUM_VERTICES(NUM_VERTICES),
    .MAX_DEGREE(MAX_DEGREE),
    .NUM_LANES(NUM_LANES),
    .ADJ_FILE(ADJ_FILE),
    .DEGREE_FILE(DEGREE_FILE)
) adj_deg_rom (
    .clk(clk),
    .vertex_in(rom_vertex_in),
    .adjacency_addr(rom_adj_addr),
    .neighbor_out(rom_neighbor_out),
    .degree_out(rom_degree_out)
);

state_t current_state, next_state;

assign busy = (current_state != IDLE);
assign done = (current_state == DONE);
assign no_neighbor = (degree_reg == 0);


generate
    for (genvar lane = 0; lane < NUM_LANES; lane++) begin
        assign neighbor_out[lane] = rom_neighbor_out[lane];
        assign advance_to_next_neighbor[lane] = (neighbor_ready[lane]) && (neighbor_valid[lane]);
    end
endgenerate


always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_state <= IDLE;
        for(int i = 0; i < NUM_LANES; i++)
                slot_counter[i] <= i; // Reset slot counter
        vertex_reg <= '0;
        degree_reg <= '0;
        adj_addr_reg <= '0;
        next_adj_addr_reg <= '0;
    end else begin
        current_state <= next_state;
        if (current_state == IDLE && start) begin
            vertex_reg <= vertex_in;
            for(int i = 0; i < NUM_LANES; i++)
                slot_counter[i] <= i; // Reset slot counter
        end 
        else if (current_state == LOAD_DEGREE) begin
            degree_reg <= rom_degree_out;
            for (int lane = 0; lane < NUM_LANES; lane++) begin
                adj_addr_reg[lane] <= ADJ_ADDR_BITS'(vertex_reg * MAX_DEGREE + lane);
                next_adj_addr_reg[lane] <= ADJ_ADDR_BITS'(vertex_reg * MAX_DEGREE + lane + NUM_LANES);
            end
        end
        else if (current_state == OUTPUT) begin
            for(int i = 0; i < NUM_LANES; i++) begin
                if(advance_to_next_neighbor[i]) begin
                    if (slot_counter[i] + NUM_LANES < degree_reg) begin
                        slot_counter[i] <= slot_counter[i] + NUM_LANES;
                        adj_addr_reg[i] <= next_adj_addr_reg[i];
                        next_adj_addr_reg[i] <= next_adj_addr_reg[i] + NUM_LANES;
                    end
                    else
                        slot_counter[i] <= degree_reg;
                end
            end
        end
    end
end

always_comb begin
    next_state = current_state; // Default to current state
    
    for(int i = 0; i < NUM_LANES; i++) begin
        neighbor_valid[i] = 1'b0;
        rom_adj_addr[i] = adj_addr_reg[i];
        lane_finished[i] = '0;
    end

    rom_vertex_in = vertex_reg; // Default to the current vertex in the ROM
    case (current_state)
        IDLE: begin
            if (start) begin
                next_state = LOAD_DEGREE; // If start is asserted, go to LOAD_DEGREE state
                rom_vertex_in = vertex_in; // Load the new vertex into the ROM
            end
            else begin
                next_state = IDLE;
            end
        end
        LOAD_DEGREE: begin
            for (int i = 0; i < NUM_LANES; i++) begin
                rom_adj_addr[i] = ADJ_ADDR_BITS'(vertex_reg * MAX_DEGREE + i);
            end
            next_state = OUTPUT;
        end
        OUTPUT: begin
            if (degree_reg > 0)
                for(int i = 0; i < NUM_LANES; i++) begin
                    if(slot_counter[i] < degree_reg)
                        neighbor_valid[i] = 1'b1;
                    else
                        neighbor_valid[i] = 1'b0;
                end
            else
                for(int i = 0; i < NUM_LANES; i++)
                    neighbor_valid[i] = 1'b0;


            for (int i = 0; i < NUM_LANES; i++) begin
                lane_finished[i] = 
                    (slot_counter[i] >= degree_reg) ||
                    (advance_to_next_neighbor[i] &&
                    (int'(slot_counter[i]) + NUM_LANES >= degree_reg));
            end

            if (no_neighbor) //If this vertex has no neighbors go to DONE directly
                next_state = DONE;
            else begin
                if (&lane_finished) //Is true when every lane is finished. Recommended by AI.
                    next_state = DONE;
                else
                    next_state = OUTPUT;
            end

            for(int i = 0; i < NUM_LANES; i++) begin
                if (advance_to_next_neighbor[i] && (slot_counter[i] + NUM_LANES < degree_reg)) begin
                    // Request the next neighbor from the ROM during the
                    // current neighbor's acknowledgment, that way we do not need
                    // to return to READ_ROM between neighbors. Keep the current slot
                    // if the core is not ready or the last neighbor has been reached.
                    rom_adj_addr[i] = next_adj_addr_reg[i];
                end
            end
        end
        DONE: begin
            next_state = IDLE;
        end
        default: begin
            next_state = IDLE; // Default case
        end
    endcase
end

endmodule