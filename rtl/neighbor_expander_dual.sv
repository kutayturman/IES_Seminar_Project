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

localparam int BUFFER_DEPTH = (MAX_DEGREE + NUM_LANES - 1) / NUM_LANES;
localparam int GROUP_BITS = $clog2(BUFFER_DEPTH + 1);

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

logic accept_start;

logic [VERTEX_BITS-1:0] neighbor_buffer [0:NUM_LANES-1][0:BUFFER_DEPTH-1];
logic [GROUP_BITS-1:0] filled_groups;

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
assign accept_start = start && (current_state == IDLE || done);

generate
    for (genvar lane = 0; lane < NUM_LANES; lane++) begin
        assign advance_to_next_neighbor[lane] = (neighbor_ready[lane]) && (neighbor_valid[lane]);
        assign neighbor_out[lane] = neighbor_valid[lane]
                                    ? neighbor_buffer[lane][slot_counter[lane] / NUM_LANES]
                                    : '0;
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
    end else begin
        current_state <= next_state;
        if (accept_start) begin
            vertex_reg <= vertex_in;
            for(int i = 0; i < NUM_LANES; i++)
                slot_counter[i] <= i; // Reset slot counter
        end 
        else if (current_state == LOAD_DEGREE) begin
            degree_reg <= rom_degree_out;
            filled_groups <= 1;

            for (int lane = 0; lane < NUM_LANES; lane++) begin
                neighbor_buffer[lane][0] <= rom_neighbor_out[lane];

                adj_addr_reg[lane] <=
                    ADJ_ADDR_BITS'(vertex_reg * MAX_DEGREE
                                + 2 * NUM_LANES + lane);
            end
        end
        else if (current_state == OUTPUT) begin

            // Fetch independently of consumption.
            if (filled_groups < BUFFER_DEPTH) begin
                for (int i = 0; i < NUM_LANES; i++) begin
                    neighbor_buffer[i][filled_groups] <= rom_neighbor_out[i];
                    adj_addr_reg[i] <= adj_addr_reg[i] + NUM_LANES;
                end

                filled_groups <= filled_groups + 1'b1;
            end

            // Consumption.
            for (int i = 0; i < NUM_LANES; i++) begin
                if (advance_to_next_neighbor[i]) begin
                    if (slot_counter[i] + NUM_LANES < degree_reg)
                        slot_counter[i] <= slot_counter[i] + NUM_LANES;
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
        IDLE, DONE: begin
            rom_vertex_in = vertex_in; // Load the new vertex into the ROM
            
            //Fetch the first group earlier so that we can register it during 
            //LOAD_DEGREE without delaying its consumption
            for (int i = 0; i < NUM_LANES; i++) begin
                rom_adj_addr[i] =
                    ADJ_ADDR_BITS'(vertex_in * MAX_DEGREE + i);
            end  
            if (accept_start) begin
                next_state = LOAD_DEGREE; // If start is asserted, go to LOAD_DEGREE state
            end
            else begin
                next_state = IDLE;
            end
        end
        LOAD_DEGREE: begin
            for (int i = 0; i < NUM_LANES; i++) begin
            rom_adj_addr[i] = (NUM_LANES + i < MAX_DEGREE)
                ? ADJ_ADDR_BITS'(vertex_reg * MAX_DEGREE + NUM_LANES + i)
                : '0;
        end
            next_state = OUTPUT;
        end
        OUTPUT: begin
           for (int i = 0; i < NUM_LANES; i++) begin
                neighbor_valid[i] =
                    (slot_counter[i] < degree_reg) &&
                    (slot_counter[i] / NUM_LANES < filled_groups);

                rom_adj_addr[i] =
                    ((int'(filled_groups) + 1) * NUM_LANES + i < MAX_DEGREE)
                    ? adj_addr_reg[i]
                    : '0;
            end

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
        end
        default: begin
            next_state = IDLE; // Default case
        end
    endcase
end

endmodule