module queue_system #(
    parameter int NUM_FIFO = 4,
    parameter int NUM_VERTICES = 1440,
    parameter int DISTANCE_BITS = 32,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int FIFO_BITS = $clog2(NUM_FIFO)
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

    output logic [FIFO_BITS-1:0] selected_fifo,
    output logic [VERTEX_BITS-1:0] vertex_out,
    output logic [DISTANCE_BITS-1:0] distance_out,
    output logic valid_out
);

logic [NUM_FIFO-1:0] head_valid_signal;
logic [NUM_FIFO*VERTEX_BITS-1:0] head_vertex_signal;
logic [NUM_FIFO*DISTANCE_BITS-1:0] head_distance_signal;

logic [FIFO_BITS-1:0] selected_fifo_comb;
logic [VERTEX_BITS-1:0] vertex_out_comb;
logic [DISTANCE_BITS-1:0] distance_out_comb;
logic valid_out_comb;

fifo_controller #(
    .NUM_FIFO(NUM_FIFO),
    .FIFO_BITS(FIFO_BITS),
    .NUM_VERTICES(NUM_VERTICES),
    .VERTEX_BITS(VERTEX_BITS),
    .DISTANCE_BITS(DISTANCE_BITS)
) fifo_ctrl (
    .clk(clk),
    .rst_n(rst_n),
    .enq_valid(enq_valid),
    .enq_fifo(enq_fifo),
    .enq_vertex(enq_vertex),
    .enq_distance(enq_distance),
    .deq_valid(deq_valid),
    .deq_fifo(deq_fifo),
    .busy(busy),
    .done(done),
    .head_valid(head_valid_signal),
    .head_vertex(head_vertex_signal),
    .head_distance(head_distance_signal)
);

min_selector #(
    .NUM_FIFO(NUM_FIFO),
    .FIFO_BITS(FIFO_BITS),
    .VERTEX_BITS(VERTEX_BITS),
    .DISTANCE_BITS(DISTANCE_BITS)
) min_sel (
    .valid(head_valid_signal),
    .distance(head_distance_signal),
    .vertex_id(head_vertex_signal),
    .selected_fifo(selected_fifo_comb),
    .vertex_out(vertex_out_comb),
    .distance_out(distance_out_comb),
    .valid_out(valid_out_comb)
);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        selected_fifo <= '0;
        vertex_out    <= '0;
        distance_out  <= '0;
        valid_out     <= 1'b0;
    end
    else if (done) begin
        selected_fifo <= selected_fifo_comb;
        vertex_out    <= vertex_out_comb;
        distance_out  <= distance_out_comb;
        valid_out     <= valid_out_comb;
    end
end

endmodule