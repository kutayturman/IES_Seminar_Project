`timescale 1ns/1ps

module tb_vertex_state_dual;

    localparam int NUM_VERTICES = 64;
    localparam int DISTANCE_BITS = 64;
    localparam int NUM_BANKS = 4;
    localparam int NUM_LANES = 2;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS;

    logic clk = 1'b0;
    logic write_en = 1'b0;
    logic [VERTEX_BITS-1:0] write_addr = '0;
    logic [STATE_BITS-1:0] vertex_write = '0;

    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] read_addr = '0;
    logic [NUM_LANES-1:0] read_valid = '0;
    logic [NUM_LANES-1:0] read_ready;
    logic [NUM_LANES-1:0] read_data_valid;
    logic [NUM_LANES-1:0][STATE_BITS-1:0] vertex_read;

    always #5 clk = ~clk;

    vertex_state_dual #(
        .NUM_VERTICES(NUM_VERTICES),
        .DISTANCE_BITS(DISTANCE_BITS),
        .NUM_BANKS(NUM_BANKS),
        .NUM_LANES(NUM_LANES)
    ) dut (
        .clk(clk),
        .write_en(write_en),
        .write_addr(write_addr),
        .vertex_write(vertex_write),
        .read_addr(read_addr),
        .read_valid(read_valid),
        .read_ready(read_ready),
        .read_data_valid(read_data_valid),
        .vertex_read(vertex_read)
    );

    // Generate a unique, predictable value for each vertex.
    function automatic logic [STATE_BITS-1:0] expected_data(
        input int vertex
    );
        return STATE_BITS'(vertex + 100);
    endfunction

    // Issue two read requests and verify arbitration and returned data.
    task automatic check_read(
        input string test_name,
        input int addr0,
        input int addr1,
        input logic [NUM_LANES-1:0] valid,
        input logic [NUM_LANES-1:0] expected_ready
    );

        // Drive requests before the rising clock edge.
        read_addr[0] = VERTEX_BITS'(addr0);
        read_addr[1] = VERTEX_BITS'(addr1);
        read_valid = valid;

        // Allow combinational arbitration to settle.
        #1;

        if (read_ready !== expected_ready)
            $fatal(1, "%s: Expected ready=%b, got=%b",
                   test_name, expected_ready, read_ready);

        // Verify the synchronous memory response.
        @(posedge clk);
        #1;

        if (read_data_valid !== expected_ready)
            $fatal(1, "%s: Expected data_valid=%b, got=%b",
                   test_name, expected_ready, read_data_valid);

        // Check data only for accepted lanes.
        if (expected_ready[0]) begin
            if (vertex_read[0] !== expected_data(addr0))
                $fatal(1, "%s: Incorrect lane 0 data",
                       test_name);
        end

        if (expected_ready[1]) begin
            if (vertex_read[1] !== expected_data(addr1))
                $fatal(1, "%s: Incorrect lane 1 data",
                       test_name);
        end

        $display("PASS: %s", test_name);

        @(negedge clk);

    endtask

    initial begin

        // Initialize every vertex through the write port.
        @(negedge clk);

        for (int v = 0; v < NUM_VERTICES; v++) begin
            write_en = 1'b1;
            write_addr = VERTEX_BITS'(v);
            vertex_write = expected_data(v);
            @(negedge clk);
        end

        write_en = 1'b0;

        // Both lanes request different banks.
        check_read("Different banks",
                   42, 47, 2'b11, 2'b11);

        // Both lanes request the same bank.
        check_read("Bank conflict",
                   42, 46, 2'b11, 2'b01);

        // Retry the rejected request.
        check_read("Retry stalled lane",
                   42, 46, 2'b10, 2'b10);

        // Only one active lane.
        check_read("Lane 0 only",
                   42, 47, 2'b01, 2'b01);

        check_read("Lane 1 only",
                   42, 47, 2'b10, 2'b10);

        // Neither lane requests data.
        check_read("Neither lane active",
                   42, 47, 2'b00, 2'b00);

        // Both lanes request the exact same vertex.
        check_read("Same vertex",
                   42, 42, 2'b11, 2'b01);

        // Consecutive requests with changing bank selections.
        check_read("Consecutive read A",
                   0, 1, 2'b11, 2'b11);

        check_read("Consecutive read B",
                   3, 2, 2'b11, 2'b11);

        check_read("Consecutive read C",
                   13, 12, 2'b11, 2'b11);

        // Verify every stored vertex using both lanes.
        for (int v = 0; v < NUM_VERTICES; v += 2) begin
            check_read("Full memory verification",
                       v, v + 1, 2'b11, 2'b11);
        end

        read_valid = '0;

        $display("PASS: All vertex_state_dual tests passed.");
        $finish;

    end

    initial begin
        #100us;
        $fatal(1, "Simulation timed out");
    end

endmodule