module rom #(
    parameter int DEPTH  = 64,
    parameter int DATA_W = 4,
    parameter int ADDR_W = $clog2(DEPTH),
    parameter string MEM_FILE = "adjacency16.mem"
)(
    input  logic                  clk,
    input  logic [ADDR_W-1:0]     read_addr,
    output logic [DATA_W-1:0]     read_data
);

    (* rom_style = "block" *)
    logic [DATA_W-1:0] mem [0:DEPTH-1];

    initial begin
        $readmemh(MEM_FILE, mem);
    end

    always_ff @(posedge clk) begin
        read_data <= mem[read_addr];

    end

endmodule