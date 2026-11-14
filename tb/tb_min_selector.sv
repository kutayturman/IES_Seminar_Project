`timescale 1ns/1ps

module tb_min_selector;

    localparam int NUM_FIFO = 4;

    logic [3:0] valid;
    logic [127:0] distance;
    logic [43:0] vertex_id;

    logic [1:0] selected_fifo;
    logic [10:0] vertex_out;
    logic [31:0] distance_out;
    logic valid_out;

    min_selector #(.NUM_FIFO(NUM_FIFO)) dut (
        .valid(valid),
        .distance(distance),
        .vertex_id(vertex_id),
        .selected_fifo(selected_fifo),
        .vertex_out(vertex_out),
        .distance_out(distance_out),
        .valid_out(valid_out)
    );

    initial begin
        // FIFO 0 -> vertex 10
        // FIFO 1 -> vertex 11
        // FIFO 2 -> vertex 12
        // FIFO 3 -> vertex 13
        vertex_id = {11'd13, 11'd12, 11'd11, 11'd10};

        valid = 4'b1011;
        distance = {32'd10, 32'd0, 32'd7, 32'd12};
        #10;
        if (selected_fifo !== 1 || vertex_out !== 11 ||
            distance_out !== 7 || valid_out !== 1)
            $fatal(1, "Test 1 FAILED");
        $display("Test 1 PASSED");

        valid = 4'b1111;
        distance = {32'd10, 32'd5, 32'd7, 32'd12};
        #10;
        if (selected_fifo !== 2 || vertex_out !== 12 ||
            distance_out !== 5 || valid_out !== 1)
            $fatal(1, "Test 2 FAILED");
        $display("Test 2 PASSED");

        valid = 4'b1111;
        distance = {32'd20, 32'd15, 32'd8, 32'd8};
        #10;
        if (selected_fifo !== 0 || vertex_out !== 10 ||
            distance_out !== 8 || valid_out !== 1)
            $fatal(1, "Test 3 FAILED");
        $display("Test 3 PASSED");

        valid = 4'b0000;
        #10;
        if (valid_out !== 0)
            $fatal(1, "Test 4 FAILED");
        $display("Test 4 PASSED");

        $display("ALL TESTS PASSED");
        $finish;
    end

endmodule
