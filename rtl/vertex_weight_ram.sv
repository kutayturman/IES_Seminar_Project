module vertex_weight_ram #(
    parameter int NUM_VERTICES = 1440,
    parameter int WEIGHT_BITS = 32,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES)
)(
    input  logic clk,
    input  logic write_en,
    input  logic [VERTEX_BITS-1:0] write_addr,
    input  logic [VERTEX_BITS-1:0] read_addr,
    input  logic [WEIGHT_BITS-1:0] weight_write,
    output logic [WEIGHT_BITS-1:0] weight_read
);

    logic [WEIGHT_BITS-1:0] weights [0:NUM_VERTICES-1];

    always_ff @(posedge clk) begin
        weight_read <= weights[read_addr];

        if (write_en)
            weights[write_addr] <= weight_write;
    end

endmodule