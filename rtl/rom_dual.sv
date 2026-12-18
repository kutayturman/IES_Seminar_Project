module rom_dual #(
    parameter int DEPTH  = 64,
    parameter int DATA_W = 4,
    parameter int NUM_LANES = 2,
    parameter int ADDR_W = $clog2(DEPTH),
    parameter string MEM_FILE = "adjacency16.mem"
)(
    input  logic clk,
    input  logic [NUM_LANES-1:0][ADDR_W-1:0] read_addr,
    output logic [NUM_LANES-1:0][DATA_W-1:0] read_data
);

    (* rom_style = "block" *)
    logic [DATA_W-1:0] mem [0:DEPTH-1];

    initial begin
        $readmemh(MEM_FILE, mem);
    end

    always_ff @(posedge clk) begin
        for(int i = 0; i < NUM_LANES; i++)
            read_data[i] <= mem[read_addr[i]];
    end

endmodule