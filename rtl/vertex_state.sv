module vertex_state #(
    parameter int NUM_VERTICES = 1440,
    parameter int DISTANCE_BITS = 64,
    parameter int NUM_BANKS = 4,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS,
    localparam int BANK_BITS = $clog2(NUM_BANKS),
    localparam int ROW_BITS = VERTEX_BITS - BANK_BITS,
    localparam int BANK_DEPTH = (NUM_VERTICES + NUM_BANKS - 1) / NUM_BANKS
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

    logic [BANK_BITS-1:0] write_bank;
    logic [ROW_BITS-1:0] write_row;
    logic [BANK_BITS-1:0] read_bank;
    logic [ROW_BITS-1:0] read_row;

    assign write_bank = write_addr[BANK_BITS-1:0];
    assign write_row  = write_addr[VERTEX_BITS-1:BANK_BITS];
    assign read_bank = read_addr[BANK_BITS-1:0];
    assign read_row  = read_addr[VERTEX_BITS-1:BANK_BITS];

    vertex_state_t bank_read_data [NUM_BANKS];
    logic [BANK_BITS-1:0] read_bank_reg;
    assign vertex_read = bank_read_data[read_bank_reg];

    always_ff @(posedge clk)
        read_bank_reg <= read_bank;

    generate
         for (genvar i = 0; i < NUM_BANKS; i++) begin : bank_gen
            (* ram_style = "block" *)
            logic [STATE_BITS-1:0] bank [0:BANK_DEPTH-1];

            logic [STATE_BITS-1:0] bank_read_q;

            assign bank_read_data[i] = bank_read_q;

            always_ff @(posedge clk) begin
                bank_read_q <= bank[read_row];

                if (write_en && write_bank == i)
                    bank[write_row] <= vertex_write;
            end
        end
    endgenerate

endmodule
