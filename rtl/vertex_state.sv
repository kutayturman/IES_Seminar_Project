module vertex_state #(
    parameter int NUM_VERTICES = 1440,
    parameter int DISTANCE_BITS = 32,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS
)(
    input logic clk,
    input logic write_en,
    input logic [VERTEX_BITS-1:0] write_addr,
    input logic [VERTEX_BITS-1:0] read_addr,
    input logic [STATE_BITS-1:0] vertex_write,
    output logic [STATE_BITS-1:0] vertex_read
);

    typedef struct packed {
        logic discovered;
        logic [DISTANCE_BITS-1:0] distance;
        logic [VERTEX_BITS-1:0] parent; // Parent vertex ID, 2047 is no parent
    } vertex_state_t;


    vertex_state_t vertex_state [NUM_VERTICES];

    always_ff @(posedge clk) begin
        vertex_read <= vertex_state[read_addr];

        if (write_en)
            vertex_state[write_addr] <= vertex_write;
    end


endmodule