module adjacency_degree_rom_dual #(
    parameter int NUM_VERTICES = 1440,
    parameter int MAX_DEGREE = 11,
    parameter int NUM_LANES = 2,
    parameter string ADJ_FILE    = "adjacency1440.mem",
    parameter string DEGREE_FILE = "degree1440.mem",
    localparam int NUM_ADJ_SLOTS = NUM_VERTICES * MAX_DEGREE,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int ADDR_BITS = $clog2(NUM_ADJ_SLOTS),
    localparam int SLOT_BITS = $clog2(MAX_DEGREE),
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1)
)(
    input  logic clk,
    input  logic [VERTEX_BITS-1:0] vertex_in,
    input  logic [NUM_LANES-1:0][SLOT_BITS-1:0] slot_in,

    output logic [NUM_LANES-1:0][VERTEX_BITS-1:0] neighbor_out,
    output logic [DEGREE_W-1:0] degree_out
);

logic [NUM_LANES-1:0][ADDR_BITS-1:0] adjacency_addr;

generate
    for (genvar lane = 0; lane < NUM_LANES; lane++)
        assign adjacency_addr[lane] = vertex_in * MAX_DEGREE + slot_in[lane];
endgenerate

rom_dual #(
    .DEPTH(NUM_ADJ_SLOTS),
    .NUM_LANES(NUM_LANES),
    .DATA_W(VERTEX_BITS),
    .MEM_FILE(ADJ_FILE)
) adjacency_rom (
    .clk(clk),
    .read_addr(adjacency_addr),
    .read_data(neighbor_out)
);
rom #(
    .DEPTH(NUM_VERTICES),
    .DATA_W(DEGREE_W),
    .MEM_FILE(DEGREE_FILE)
) degree_rom (
    .clk(clk),
    .read_addr(vertex_in),
    .read_data(degree_out)
);
endmodule