module bram (
    input  logic       clk,
    input  logic [3:0] read_addr,
    output logic [7:0] read_data,
    input  logic       write_enable,
    input  logic [3:0] write_addr,
    input  logic [7:0] write_data
);

    (* ram_style = "block" *)
    logic [7:0] mem [0:15];

    always_ff @(posedge clk) begin
        read_data <= mem[read_addr];

        if (write_enable)
            mem[write_addr] <= write_data;
    end

endmodule