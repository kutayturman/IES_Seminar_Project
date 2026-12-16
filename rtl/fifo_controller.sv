module fifo_controller #(
    parameter int NUM_FIFO = 4,
    parameter int FIFO_BITS = $clog2(NUM_FIFO),
    parameter int NUM_VERTICES = 1440,
    parameter int VERTEX_BITS = $clog2(NUM_VERTICES),
    parameter int DISTANCE_BITS = 32,
    parameter int INVALID = {VERTEX_BITS{1'b1}}
)(
    input logic clk,
    input logic rst_n,

    input logic enq_valid,
    input logic [FIFO_BITS-1:0] enq_fifo,
    input logic [VERTEX_BITS-1:0] enq_vertex,
    input logic [DISTANCE_BITS-1:0] enq_distance,

    input logic deq_valid,
    input logic [FIFO_BITS-1:0] deq_fifo,

    output logic busy,
    output logic done,

    output logic [NUM_FIFO-1:0] head_valid,
    output logic [NUM_FIFO*VERTEX_BITS-1:0] head_vertex,
    output logic [NUM_FIFO*DISTANCE_BITS-1:0] head_distance
);

typedef enum logic [2:0] {
    IDLE,
    DEQUEUE_UPDATE,
    DONE
} state_t;

state_t current_state, next_state;

logic [FIFO_BITS-1:0] pending_fifo;
logic [VERTEX_BITS-1:0] pending_vertex;
logic [DISTANCE_BITS-1:0] pending_distance;

assign busy = (current_state != IDLE);
assign done = (current_state == DONE);

typedef struct packed {
    logic valid;
    logic [DISTANCE_BITS-1:0] head_distance;
    logic [VERTEX_BITS-1:0] head_vertex;
    logic [VERTEX_BITS-1:0] tail_vertex;
} fifo_t;

typedef struct packed {
    logic [DISTANCE_BITS-1:0] memory_distance;
    logic [VERTEX_BITS-1:0] memory_vertex;
} memory_t;

fifo_t fifos [NUM_FIFO];
memory_t temp_next_mem;

(* ram_style = "block" *)
logic [DISTANCE_BITS+VERTEX_BITS-1:0] next_mem [NUM_VERTICES];


generate
    for (genvar i = 0; i < NUM_FIFO; i++) begin : fifo_gen
        assign head_valid[i] = fifos[i].valid;
        assign head_distance[i*DISTANCE_BITS +: DISTANCE_BITS] = fifos[i].head_distance;
        assign head_vertex[i*VERTEX_BITS +: VERTEX_BITS] = fifos[i].head_vertex;
    end
endgenerate

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        current_state <= IDLE;
        for (int i = 0; i < NUM_FIFO; i++) begin
            fifos[i].valid <= 1'b0;
            fifos[i].tail_vertex <= INVALID;
            fifos[i].head_vertex <= INVALID;
            fifos[i].head_distance <= '0;
        end
    end else begin
        current_state <= next_state;

        if (current_state == IDLE) begin
            if (enq_valid) begin
                pending_fifo     <= enq_fifo;
                pending_vertex   <= enq_vertex;
                pending_distance <= enq_distance;
                if (fifos[enq_fifo].valid == 1'b0) begin
                    fifos[enq_fifo].valid <= 1'b1;
                    fifos[enq_fifo].tail_vertex <= enq_vertex;
                    fifos[enq_fifo].head_vertex <= enq_vertex;
                    fifos[enq_fifo].head_distance <= enq_distance;
                end
                else begin // If the FIFO is already valid, we can update the tail vertex and head distance if needed
                    fifos[enq_fifo].tail_vertex <= enq_vertex;
                end
            end
            else if (deq_valid) begin
                pending_fifo     <= deq_fifo;
                if (fifos[deq_fifo].valid != 1'b0) begin
                    if (fifos[deq_fifo].head_vertex == fifos[deq_fifo].tail_vertex) begin // FIFO has one vertex, so after dequeue it will be empty
                        fifos[deq_fifo].valid <= 1'b0; // Mark the FIFO as invalid
                        fifos[deq_fifo].head_vertex <= INVALID; 
                        fifos[deq_fifo].tail_vertex <= INVALID; 
                    end 
                end
            end
        end
        if (current_state == DEQUEUE_UPDATE) begin
            if (fifos[pending_fifo].valid != 1'b0) begin
                fifos[pending_fifo].head_vertex <= temp_next_mem.memory_vertex; // Update the head vertex to the new head
                fifos[pending_fifo].head_distance <= temp_next_mem.memory_distance; // Update the head distance to the new head distance
            end
        end
    end
end


// Previously, memory accesses were handled in the same sequential block
// as the controller logic. This caused Vivado to implement the memory
// using registers and LUTs instead of BRAM. Moving the memory accesses
// to a separate synchronous block without an asynchronous reset  allows 
// Vivado to infer BRAM, significantly reducing resource utilization
// without adding extra clock cycles. Honestly this was recommended by AI.
// I could not figure it out myself at first.

always_ff @(posedge clk) begin
    if (rst_n && current_state == IDLE) begin
        if (enq_valid) begin
            if (fifos[enq_fifo].valid)
                next_mem[fifos[enq_fifo].tail_vertex] <= {enq_distance, enq_vertex};
        end
        else if (deq_valid) begin
            if (fifos[deq_fifo].valid && 
                fifos[deq_fifo].head_vertex != fifos[deq_fifo].tail_vertex)
                temp_next_mem <= next_mem[fifos[deq_fifo].head_vertex];
        end
    end
end


always_comb begin
    // Default assignments
    next_state = current_state; // Default to current state
    case (current_state)
        IDLE: begin
            if (enq_valid) begin
                next_state = DONE; // After enqueue, go to DONE
            end
            else if (deq_valid) begin
                if (fifos[deq_fifo].valid == 1'b0 || fifos[deq_fifo].head_vertex == fifos[deq_fifo].tail_vertex) begin
                    next_state = DONE; // If FIFO has one vertex, after dequeue it will be empty, so go to DONE
                end
                else begin
                    next_state = DEQUEUE_UPDATE; // If FIFO is not empty, go to UPDATE state
                end
            end
            else begin
                next_state = IDLE;
            end
        end
        DEQUEUE_UPDATE: begin
            next_state = DONE; // After updating, go back to IDLE
        end
        default: begin
            next_state = IDLE; // Default case
        end
    endcase
end

endmodule
