module vertex_state_dual #(
    parameter int NUM_VERTICES = 1440,
    parameter int DISTANCE_BITS = 32,
    parameter int NUM_BANKS = 4,
    parameter int NUM_LANES = 2,
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES),
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS,
    localparam int BANK_BITS = $clog2(NUM_BANKS),
    localparam int ROW_BITS = VERTEX_BITS - BANK_BITS,
    localparam int BANK_DEPTH = (NUM_VERTICES + NUM_BANKS - 1) / NUM_BANKS
)(
    input logic clk,
    input logic [NUM_LANES-1:0] write_valid,
    input logic [NUM_LANES-1:0][VERTEX_BITS-1:0] write_addr,
    input  logic [NUM_LANES-1:0][VERTEX_BITS-1:0] read_addr,
    input  logic [NUM_LANES-1:0] read_valid,
    input logic [NUM_LANES-1:0][STATE_BITS-1:0] vertex_write,
    output logic [NUM_LANES-1:0] read_ready,                                                  
    output logic [NUM_LANES-1:0] read_data_valid,
    output logic [NUM_LANES-1:0][STATE_BITS-1:0] vertex_read,
    output logic [NUM_LANES-1:0] write_ready
);

    typedef struct packed {
        logic discovered;
        logic [DISTANCE_BITS-1:0] distance;
        logic [VERTEX_BITS-1:0] parent; // Parent vertex ID, 2047 is no parent
    } vertex_state_t;

    logic [NUM_LANES-1:0][BANK_BITS-1:0] write_bank;
    logic [NUM_LANES-1:0][ROW_BITS-1:0] write_row;
    logic [NUM_BANKS-1:0][ROW_BITS-1:0] bank_write_row;

    logic [NUM_LANES-1:0][BANK_BITS-1:0] read_bank;
    logic [NUM_LANES-1:0][ROW_BITS-1:0]  read_row;
    logic [NUM_BANKS-1:0][ROW_BITS-1:0] bank_read_row;

    logic [NUM_LANES-1:0][BANK_BITS-1:0] read_bank_reg;
    logic [NUM_BANKS-1:0] bank_taken_read;
    logic [NUM_BANKS-1:0] bank_taken_write;

    vertex_state_t bank_read_data [NUM_BANKS];
    vertex_state_t bank_write_data [NUM_BANKS];
    
    generate
    for (genvar i = 0; i < NUM_LANES; i++) begin : lane_gen
        assign read_bank[i] = read_addr[i][BANK_BITS-1:0];
        assign read_row[i]  = read_addr[i][VERTEX_BITS-1:BANK_BITS];
        assign write_bank[i] = write_addr[i][BANK_BITS-1:0];
        assign write_row[i]  = write_addr[i][VERTEX_BITS-1:BANK_BITS];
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
            assign vertex_read[i] = bank_read_data[read_bank_reg[i]];
        end
    endgenerate

    generate
         for (genvar i = 0; i < NUM_BANKS; i++) begin : bank_gen
            (* ram_style = "block" *)
            logic [STATE_BITS-1:0] bank [0:BANK_DEPTH-1];

            logic [STATE_BITS-1:0] bank_read_q;

            assign bank_read_data[i] = bank_read_q;

            always_ff @(posedge clk) begin
                // Read the local row assigned to this bank
                bank_read_q <= bank[bank_read_row[i]];
                if (bank_taken_write[i])
                    bank[bank_write_row[i]] <= bank_write_data[i];
            end
        end
    endgenerate

    always_comb begin
        bank_taken_read = '0;
        read_ready = '0;
        bank_read_row = '0;

        bank_taken_write = '0;
        write_ready = '0;
        bank_write_row = '0;

        
        for (int b = 0; b < NUM_BANKS; b++)
            bank_write_data[b] = '0;

        for (int i = 0; i < NUM_LANES; i++) begin
            if (read_valid[i]) begin
                if (!bank_taken_read[read_bank[i]]) begin
                    // Reserve the requested bank.
                    bank_taken_read[read_bank[i]] = 1'b1;
                    // Accept the lane's read request.
                    read_ready[i] = 1'b1;
                    // Route the lane's local row address to its requested bank.
                    // read_row is indexed by lane, bank_read_row by bank.
                    bank_read_row[read_bank[i]] = read_row[i];
                end
            end
            if (write_valid[i]) begin
                if (!bank_taken_write[write_bank[i]]) begin
                    // Reserve the requested bank.
                    bank_taken_write[write_bank[i]] = 1'b1;
                    // Accept the lane's read request.
                    write_ready[i] = 1'b1;
                    // Route the lane's local row address to its requested bank.
                    // read_row is indexed by lane, bank_read_row by bank.
                    bank_write_row[write_bank[i]] = write_row[i];
                    bank_write_data[write_bank[i]] = vertex_write[i];
                end
            end
        end
    end

endmodule
