module vertex_weight_ram #(
    parameter int NUM_VERTICES = 1440,
    parameter int WEIGHT_ID_BITS = 2,
    parameter int NUM_BANKS = 4,
    parameter int WEIGHT_VALUE_BITS = 64,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int BANK_BITS = $clog2(NUM_BANKS),
    localparam int ROW_BITS = VERTEX_BITS - BANK_BITS,
    localparam int BANK_DEPTH = (NUM_VERTICES + NUM_BANKS - 1) / NUM_BANKS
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

    logic [BANK_BITS-1:0] write_bank;
    logic [ROW_BITS-1:0] write_row;
    logic [BANK_BITS-1:0] read_bank;
    logic [ROW_BITS-1:0] read_row;

    assign write_bank = write_addr[BANK_BITS-1:0];
    assign write_row  = write_addr[VERTEX_BITS-1:BANK_BITS];
    assign read_bank = read_addr[BANK_BITS-1:0];
    assign read_row  = read_addr[VERTEX_BITS-1:BANK_BITS];

    weight_entry_t bank_read_data [NUM_BANKS];
    logic [BANK_BITS-1:0] read_bank_reg;
    assign weight_read_id = bank_read_data[read_bank_reg].weight_id;
    assign weight_read_value = bank_read_data[read_bank_reg].weight_value;
    assign can_enter_out = bank_read_data[read_bank_reg].can_enter;

    localparam int WEIGHT_ENTRY_BITS = WEIGHT_VALUE_BITS + WEIGHT_ID_BITS +1;

    always_ff @(posedge clk)
        read_bank_reg <= read_bank;

    generate
        for (genvar i = 0; i < NUM_BANKS; i++) begin : bank_gen
            (* ram_style = "block" *)
            logic [WEIGHT_ENTRY_BITS-1:0] bank [0:BANK_DEPTH-1];

            logic [WEIGHT_ENTRY_BITS-1:0] bank_read_q;

            assign bank_read_data[i] = bank_read_q;

            always_ff @(posedge clk) begin
                if (write_bank == i && write_en) begin
                    bank[write_row] <= {weight_write_value, weight_write_id, can_enter_in};
                end
                if (read_bank == i)
                     bank_read_q <= bank[read_row];
            end
         end
    endgenerate
    
endmodule
