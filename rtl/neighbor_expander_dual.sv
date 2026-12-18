module neighbor_expander_dual #(
    parameter int NUM_VERTICES = 1440,
    parameter int MAX_DEGREE = 11,
    parameter int NUM_LANES = 2,
    parameter string ADJ_FILE    = "adjacency1440.mem",
    parameter string DEGREE_FILE = "degree1440.mem",
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1),
    localparam int SLOT_BITS = $clog2(MAX_DEGREE + 1)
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
logic [NUM_LANES-1:0][SLOT_BITS-1:0] rom_slot_in;
logic [NUM_LANES-1:0][VERTEX_BITS-1:0] rom_neighbor_out;
logic [DEGREE_W-1:0] rom_degree_out;

logic [NUM_LANES-1:0] advance_to_next_neighbor;
logic no_neighbor;
logic [NUM_LANES-1:0] lane_finished;

typedef enum logic [1:0] {
    IDLE,
    OUTPUT,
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
    .slot_in(rom_slot_in),
    .neighbor_out(rom_neighbor_out),
    .degree_out(rom_degree_out)
);

state_t current_state, next_state;

assign busy = (current_state != IDLE);
assign done = (current_state == DONE);
assign no_neighbor = (rom_degree_out == 0);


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
    end else begin
        current_state <= next_state;
        if (current_state == IDLE && start) begin
            vertex_reg <= vertex_in;
            for(int i = 0; i < NUM_LANES; i++)
                slot_counter[i] <= i; // Reset slot counter
        end 
        else if (current_state == OUTPUT) begin
            for(int i = 0; i < NUM_LANES; i++) begin
                if(advance_to_next_neighbor[i])
                    if (slot_counter[i] + NUM_LANES < rom_degree_out)
                        slot_counter[i] <= slot_counter[i] + NUM_LANES;
                    else
                        slot_counter[i] <= rom_degree_out;
            end
        end
    end
end

always_comb begin
    next_state = current_state; // Default to current state
    
    for(int i = 0; i < NUM_LANES; i++) begin
        neighbor_valid[i] = 1'b0;
        rom_slot_in[i] = '0;
        lane_finished[i] = '0;
    end

    rom_vertex_in = vertex_reg; // Default to the current vertex in the ROM
    case (current_state)
        IDLE: begin
            if (start) begin
                next_state = OUTPUT; // If start is asserted, go to OUTPUT state
                for(int i = 0; i < NUM_LANES; i++) begin
                    rom_slot_in[i] = i;
                end
                rom_vertex_in = vertex_in; // Load the new vertex into the ROM
            end
            else begin
                next_state = IDLE;
            end
        end
        OUTPUT: begin
            if (rom_degree_out > 0)
                for(int i = 0; i < NUM_LANES; i++) begin
                    if(slot_counter[i] < rom_degree_out)
                        neighbor_valid[i] = 1'b1;
                    else
                        neighbor_valid[i] = 1'b0;
                end
            else
                for(int i = 0; i < NUM_LANES; i++)
                    neighbor_valid[i] = 1'b0;


            for (int i = 0; i < NUM_LANES; i++) begin
                lane_finished[i] = 
                    (slot_counter[i] >= rom_degree_out) ||
                    (advance_to_next_neighbor[i] &&
                    (int'(slot_counter[i]) + NUM_LANES >= rom_degree_out));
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
                if (advance_to_next_neighbor[i] && (slot_counter[i] + NUM_LANES < rom_degree_out)) begin
                    // Request the next neighbor from the ROM during the
                    // current neighbor's acknowledgment, that way we do not need
                    // to return to READ_ROM between neighbors. Keep the current slot
                    // if the core is not ready or the last neighbor has been reached.
                    rom_slot_in[i] = slot_counter[i] + NUM_LANES;
                end
                else if (neighbor_valid[i]) begin
                    rom_slot_in[i] = slot_counter[i];
                end
                else
                    rom_slot_in[i] = '0;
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