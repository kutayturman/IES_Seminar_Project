module vertex_weight_ram_dual #(
    parameter int NUM_VERTICES = 1440,
    parameter int WEIGHT_ID_BITS = 2,
    parameter int NUM_BANKS = 4,
    parameter int NUM_LANES = 2,
    parameter int WEIGHT_VALUE_BITS = 32,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int BANK_BITS = $clog2(NUM_BANKS),
    localparam int ROW_BITS = VERTEX_BITS - BANK_BITS,
    localparam int BANK_DEPTH = (NUM_VERTICES + NUM_BANKS - 1) / NUM_BANKS
)(
    input  logic clk,
    input  logic write_en,
    input  logic can_enter_in,
    input  logic [VERTEX_BITS-1:0] write_addr,
    input  logic [NUM_LANES-1:0][VERTEX_BITS-1:0] read_addr,
    input  logic [WEIGHT_ID_BITS-1:0] weight_write_id,
    input  logic [WEIGHT_VALUE_BITS-1:0] weight_write_value,
    input  logic [NUM_LANES-1:0] read_valid,
    output logic [NUM_LANES-1:0][WEIGHT_ID_BITS-1:0] weight_read_id,
    output logic [NUM_LANES-1:0][WEIGHT_VALUE_BITS-1:0] weight_read_value,
    output logic [NUM_LANES-1:0] can_enter_out,
    output logic [NUM_LANES-1:0] read_ready,                                                  
    output logic [NUM_LANES-1:0] read_data_valid
);

     typedef struct packed {
        logic [WEIGHT_VALUE_BITS-1:0] weight_value;
        logic [WEIGHT_ID_BITS-1:0] weight_id;
        logic can_enter;
    } weight_entry_t;

    logic [BANK_BITS-1:0] write_bank;
    logic [ROW_BITS-1:0] write_row;

    logic [NUM_LANES-1:0][BANK_BITS-1:0] read_bank;
    logic [NUM_LANES-1:0][ROW_BITS-1:0]  read_row;
    logic [NUM_BANKS-1:0][ROW_BITS-1:0] bank_read_row;

    logic [NUM_LANES-1:0][BANK_BITS-1:0] read_bank_reg;
    logic [NUM_BANKS-1:0] bank_taken;

    assign write_bank = write_addr[BANK_BITS-1:0];
    assign write_row  = write_addr[VERTEX_BITS-1:BANK_BITS];

    weight_entry_t bank_read_data [NUM_BANKS];
    
    localparam int WEIGHT_ENTRY_BITS = WEIGHT_VALUE_BITS + WEIGHT_ID_BITS +1;

    generate
        for (genvar i = 0; i < NUM_LANES; i++) begin : lane_gen
            assign read_bank[i] = read_addr[i][BANK_BITS-1:0];
            assign read_row[i]  = read_addr[i][VERTEX_BITS-1:BANK_BITS];
        end
    endgenerate

    generate
        for (genvar i = 0; i < NUM_LANES; i++) begin : lane_output_gen
            // Synchronize the lane's bank selection with the BRAM output.
            always_ff @(posedge clk) begin
                read_bank_reg[i] <= read_bank[i];
                read_data_valid[i] <= read_ready[i];            
            end
            // Route the selected bank's output back to this lane.
            assign weight_read_id[i] = bank_read_data[read_bank_reg[i]].weight_id;
            assign weight_read_value[i] = bank_read_data[read_bank_reg[i]].weight_value;
            assign can_enter_out[i] = bank_read_data[read_bank_reg[i]].can_enter;

        end
    endgenerate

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

                // Read the local row assigned to this bank
                bank_read_q <= bank[bank_read_row[i]];
            end
         end
    endgenerate

    always_comb begin
        bank_taken = '0;
        read_ready = '0;
        bank_read_row = '0;

        for (int i = 0; i < NUM_LANES; i++) begin
            if (read_valid[i]) begin
                if (!bank_taken[read_bank[i]]) begin
                    // Reserve the requested bank.
                    bank_taken[read_bank[i]] = 1'b1;
                    // Accept the lane's read request.
                    read_ready[i] = 1'b1;
                    // Route the lane's local row address to its requested bank.
                    // read_row is indexed by lane, bank_read_row by bank.
                    bank_read_row[read_bank[i]] = read_row[i];
                end
            end
        end
    end
    
endmodule
