
`timescale 1ns/1ps

module tb_queue_system;

    localparam int NUM_FIFO = 4;
    localparam int FIFO_BITS = $clog2(NUM_FIFO);
    parameter int NUM_VERTICES = 1440;
    parameter int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DISTANCE_BITS = 32;

    logic clk = 0;
    logic rst_n = 0;

    logic enq_valid = 0;
    logic [FIFO_BITS-1:0] enq_fifo = 0;
    logic [VERTEX_BITS-1:0] enq_vertex = 0;
    logic [DISTANCE_BITS-1:0] enq_distance = 0;

    logic deq_valid = 0;
    logic [FIFO_BITS-1:0] deq_fifo = 0;

    logic busy, done;
    logic [FIFO_BITS-1:0] selected_fifo;
    logic [VERTEX_BITS-1:0] vertex_out;
    logic [DISTANCE_BITS-1:0] distance_out;
    logic valid_out;

    // 100 MHz clock
    always #5 clk = ~clk;

    queue_system dut (
        .clk(clk),
        .rst_n(rst_n),
        .enq_valid(enq_valid),
        .enq_fifo(enq_fifo),
        .enq_vertex(enq_vertex),
        .enq_distance(enq_distance),
        .deq_valid(deq_valid),
        .deq_fifo(deq_fifo),
        .busy(busy),
        .done(done),
        .selected_fifo(selected_fifo),
        .vertex_out(vertex_out),
        .distance_out(distance_out),
        .valid_out(valid_out)
    );

    // Wait for operation completion
    task automatic wait_done;
        int count;
        count = 0;

        while (done !== 1'b1 && count < 10) begin
            @(negedge clk);
            count++;
        end

        if (done !== 1'b1)
            $fatal(1, "TIMEOUT: done never asserted");

        @(negedge clk);

        if (busy !== 1'b0)
            $fatal(1, "Controller did not return to IDLE");
    endtask

    // Enqueue into selected FIFO
    task automatic enqueue(input int vertex, input int distance, input int fifo);
        @(negedge clk);
        enq_fifo = fifo;
        enq_vertex = vertex;
        enq_distance = distance;
        enq_valid = 1;

        @(negedge clk);
        enq_valid = 0;

        wait_done();
    endtask

    // Dequeue from selected FIFO
    task automatic dequeue(input int fifo);
        @(negedge clk);
        deq_fifo = fifo;
        deq_valid = 1;

        @(negedge clk);
        deq_valid = 0;

        wait_done();
    endtask

    // Check selected FIFO head
    task automatic check_selection(
        input int fifo,
        input logic expected_valid,
        input int expected_vertex,
        input int expected_distance
    );
        if (valid_out !== expected_valid)
            $fatal(1, "Expected valid %0d, but got %0d", expected_valid, valid_out);
        if (expected_valid) begin
            if (selected_fifo !== fifo)
                $fatal(1, "Expected FIFO %0d, but got %0d", fifo, selected_fifo);
            if (vertex_out !== expected_vertex)
                $fatal(1, "FIFO %0d: vertex mismatch", fifo);
            if (distance_out !== expected_distance)
                $fatal(1, "FIFO %0d: distance mismatch", fifo);
        end

        $display("FIFO %0d PASSED: valid=%0d vertex=%0d distance=%0d",
                 fifo, expected_valid, expected_vertex, expected_distance);
    endtask

    initial begin
        // Reset
        repeat (2) @(negedge clk);
        rst_n = 1;
        #1;

        check_selection(0, 0, 0, 0);

        // Enqueue vertex 10 into FIFO 0
        enqueue(10, 5, 0);
        check_selection(0, 1, 10, 5);

        // Enqueue vertex 20 into FIFO 1
        enqueue(20, 3, 1);
        check_selection(1, 1, 20, 3);

        // Append vertex 30 to FIFO 0
        enqueue(30, 8, 0);
        check_selection(1, 1, 20, 3);

        // Remove vertex 10 from FIFO 0
        dequeue(0);
        check_selection(1, 1, 20, 3);
        // Remove vertex 20 from FIFO 1
        dequeue(1);
        check_selection(0, 1, 30, 8);
        // Remove final vertex 30 from FIFO 0
        dequeue(0);
        check_selection(0, 0, 0, 0);

        // Dequeue from an already empty FIFO
        dequeue(0);
        check_selection(0, 0, 0, 0);

        // Enqueue into FIFO 0 and FIFO 1 and check the tie breaker
        enqueue(10, 5, 0);
        enqueue(20, 5, 1);
        check_selection(0, 1, 10, 5);

        $display("ALL TESTS PASSED");
        $finish;
    end

endmodule
