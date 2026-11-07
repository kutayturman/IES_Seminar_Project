module rom #(
    parameter int DEPTH  = 16,
    parameter int DATA_W = 8,
    parameter int ADDR_W = $clog2(DEPTH)
)(
    input  logic                  clk,
    input  logic [ADDR_W-1:0]     read_addr,
    output logic [DATA_W-1:0]     read_data
);

    (* rom_style = "block" *)
    logic [DATA_W-1:0] mem [0:DEPTH-1];

    initial begin
        $readmemh("graph1440.mem", mem);
    end

    always_ff @(posedge clk) begin
        read_data <= mem[read_addr];

    end

endmodule
