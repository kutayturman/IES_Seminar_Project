module seed_ram #(
    parameter int NUM_VERTICES = 1440,
    parameter int MAX_SEEDS = NUM_VERTICES,
    localparam int SEED_BITS = $clog2(MAX_SEEDS),
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES)
)(
    input  logic clk,
    input  logic write_en,
    input  logic [SEED_BITS-1:0] write_addr,
    input  logic [VERTEX_BITS-1:0] write_vertex,
    input  logic [SEED_BITS-1:0] read_addr,
    output logic [VERTEX_BITS-1:0] read_vertex
);


    logic [VERTEX_BITS-1:0] seeds [MAX_SEEDS];

    always_ff @(posedge clk) begin
        read_vertex <= seeds[read_addr];

        if (write_en)
            seeds[write_addr] <= write_vertex;
    end

endmodule