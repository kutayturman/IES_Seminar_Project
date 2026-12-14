module vertex_weight_ram #(
    parameter int NUM_VERTICES = 1440,
    parameter int WEIGHT_ID_BITS = 2,
    parameter int WEIGHT_VALUE_BITS = 32,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES)
)(
    input  logic clk,
    input  logic write_en,
    input  logic can_enter_in,
    input  logic [VERTEX_BITS-1:0] write_addr,
    input  logic [VERTEX_BITS-1:0] read_addr,
    input  logic [WEIGHT_ID_BITS-1:0] weight_write_id,
    input  logic [WEIGHT_VALUE_BITS-1:0] weight_write_value,
    output logic [WEIGHT_ID_BITS-1:0] weight_read_id,
    output logic [WEIGHT_VALUE_BITS-1:0] weight_read_value,
    output logic can_enter_out
);

     typedef struct packed {
        logic [WEIGHT_VALUE_BITS-1:0] weight_value;
        logic [WEIGHT_ID_BITS-1:0] weight_id;
        logic can_enter;
    } weight_entry_t;

    weight_entry_t weights [0:NUM_VERTICES-1];

    always_ff @(posedge clk) begin
        weight_read_id <= weights[read_addr].weight_id;
        weight_read_value <= weights[read_addr].weight_value;
        can_enter_out <= weights[read_addr].can_enter;

        if (write_en)
            weights[write_addr] <= {weight_write_value, weight_write_id, can_enter_in};
    end

endmodule