module neighbor_expander #(
    parameter int NUM_VERTICES  = 1440,
    parameter int MAX_DEGREE   = 11,
    parameter string ADJ_FILE    = "adjacency1440.mem",
    parameter string DEGREE_FILE = "degree1440.mem",
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1),
    localparam int SLOT_BITS = $clog2(MAX_DEGREE)
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [VERTEX_BITS-1:0] vertex_in,
    input  logic neighbor_ready,
    output logic neighbor_valid,
    output logic busy,
    output logic done,
    output logic [VERTEX_BITS-1:0] neighbor_out
);

logic [VERTEX_BITS-1:0] vertex_reg;
logic [SLOT_BITS-1:0] slot_counter;

logic [VERTEX_BITS-1:0] rom_vertex_in;
logic [SLOT_BITS-1:0] rom_slot_in;
logic [VERTEX_BITS-1:0] rom_neighbor_out;
logic [DEGREE_W-1:0] rom_degree_out;

logic advance_to_next_neighbor;
logic no_neighbor;

typedef enum logic [1:0] {
    IDLE,
    READ_ROM,
    OUTPUT,
    DONE
} state_t;

adjacency_degree_rom #(
    .NUM_VERTICES(NUM_VERTICES),
    .MAX_DEGREE(MAX_DEGREE),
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
assign advance_to_next_neighbor = (neighbor_ready) && (neighbor_valid);
assign no_neighbor = (rom_degree_out == 0);

assign rom_vertex_in = vertex_reg;
assign rom_slot_in = slot_counter;

assign neighbor_out = rom_neighbor_out;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_state <= IDLE;
        slot_counter <= '0;
        vertex_reg <= '0;
    end else begin
        current_state <= next_state;
        if (current_state == IDLE && start) begin
            vertex_reg <= vertex_in;
            slot_counter <= '0; // Reset slot counter
        end 
        else if (current_state == OUTPUT && advance_to_next_neighbor) begin
            slot_counter <= slot_counter + 1;
        end
    end
end

always_comb begin
    next_state = current_state; // Default to current state
    neighbor_valid = 1'b0;
    case (current_state)
        IDLE: begin
            if (start) begin
                next_state = READ_ROM; // If start is asserted, go to READ_ROM state
            end
            else begin
                next_state = IDLE;
            end
        end
        READ_ROM: begin
            next_state = OUTPUT; // After reading ROM, go to OUTPUT state
        end
        OUTPUT: begin
            if (rom_degree_out > 0 && slot_counter < rom_degree_out)
                neighbor_valid = 1'b1;
            else
                neighbor_valid = 1'b0;
            if (no_neighbor) //If this vertex has no neighbors go to DONE directly
                next_state = DONE;
            else if (slot_counter == rom_degree_out-1) begin
                if (advance_to_next_neighbor)
                next_state = DONE; // If all neighbors have been output, go to DONE state
                else
                next_state = OUTPUT;
            end
            else if (advance_to_next_neighbor) begin
                next_state = READ_ROM;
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