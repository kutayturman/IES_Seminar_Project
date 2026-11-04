module bram #(
    parameter int DEPTH  = 16,
    parameter int DATA_W = 8,
    parameter int ADDR_W = $clog2(DEPTH)
)(
    input  logic                  clk,
    input  logic [ADDR_W-1:0]     read_addr,
    output logic [DATA_W-1:0]     read_data,
    input  logic                  write_enable,
    input  logic [ADDR_W-1:0]     write_addr,
    input  logic [DATA_W-1:0]     write_data
);

    (* ram_style = "block" *)
    logic [DATA_W-1:0] mem [0:DEPTH-1];

    always_ff @(posedge clk) begin
        read_data <= mem[read_addr];

        if (write_enable)
            mem[write_addr] <= write_data;
    end

endmodule
