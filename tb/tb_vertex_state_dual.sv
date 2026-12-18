`timescale 1ns/1ps

module tb_vertex_state_dual;

    localparam int NUM_VERTICES = 64;
    localparam int DISTANCE_BITS = 64;
    localparam int NUM_BANKS = 4;
    localparam int NUM_LANES = 2;
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int STATE_BITS = 1 + DISTANCE_BITS + VERTEX_BITS;

    logic clk = 1'b0;

    logic [NUM_LANES-1:0] write_valid = '0;
    logic [NUM_LANES-1:0] write_ready;
    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] write_addr = '0;
    logic [NUM_LANES-1:0][STATE_BITS-1:0] vertex_write = '0;

    logic [NUM_LANES-1:0][VERTEX_BITS-1:0] read_addr = '0;
    logic [NUM_LANES-1:0] read_valid = '0;
    logic [NUM_LANES-1:0] read_ready;
    logic [NUM_LANES-1:0] read_data_valid;
    logic [NUM_LANES-1:0][STATE_BITS-1:0] vertex_read;

    // Reference memory used to verify the DUT's contents.
    logic [STATE_BITS-1:0] expected_memory [NUM_VERTICES];

    always #5 clk = ~clk;

    vertex_state_dual #(
        .NUM_VERTICES(NUM_VERTICES),
        .DISTANCE_BITS(DISTANCE_BITS),
        .NUM_BANKS(NUM_BANKS),
        .NUM_LANES(NUM_LANES)
    ) dut (
        .clk(clk),
        .write_valid(write_valid),
        .write_ready(write_ready),
        .write_addr(write_addr),
        .vertex_write(vertex_write),
        .read_addr(read_addr),
        .read_valid(read_valid),
        .read_ready(read_ready),
        .read_data_valid(read_data_valid),
        .vertex_read(vertex_read)
    );

    // Generate a unique, predictable initial value for each vertex.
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

        read_addr[0] = VERTEX_BITS'(addr0);
        read_addr[1] = VERTEX_BITS'(addr1);
        read_valid = valid;

        #1;

        if (read_ready !== expected_ready)
            $fatal(1, "%s: Expected ready=%b, got=%b",
                   test_name, expected_ready, read_ready);

        @(posedge clk);
        #1;

        if (read_data_valid !== expected_ready)
            $fatal(1, "%s: Expected data_valid=%b, got=%b",
                   test_name, expected_ready, read_data_valid);

        // Check data only for accepted lanes.
        if (expected_ready[0]) begin
            if (vertex_read[0] !== expected_memory[addr0])
                $fatal(1, "%s: Incorrect lane 0 data",
                       test_name);
        end

        if (expected_ready[1]) begin
            if (vertex_read[1] !== expected_memory[addr1])
                $fatal(1, "%s: Incorrect lane 1 data",
                       test_name);
        end

        $display("PASS: %s", test_name);

        @(negedge clk);
        read_valid = '0;

    endtask

    // Issue two write requests and verify arbitration.
    task automatic check_write(
        input string test_name,
        input int addr0,
        input int addr1,
        input logic [STATE_BITS-1:0] data0,
        input logic [STATE_BITS-1:0] data1,
        input logic [NUM_LANES-1:0] valid,
        input logic [NUM_LANES-1:0] expected_ready
    );

        read_valid = '0;

        write_addr[0] = VERTEX_BITS'(addr0);
        write_addr[1] = VERTEX_BITS'(addr1);
        vertex_write[0] = data0;
        vertex_write[1] = data1;
        write_valid = valid;

        #1;

        if (write_ready !== expected_ready)
            $fatal(1, "%s: Expected write_ready=%b, got=%b",
                   test_name, expected_ready, write_ready);

        @(posedge clk);
        #1;

        // Update the reference memory only for accepted writes.
        if (expected_ready[0])
            expected_memory[addr0] = data0;

        if (expected_ready[1])
            expected_memory[addr1] = data1;

        $display("PASS: %s", test_name);

        @(negedge clk);
        write_valid = '0;

    endtask

    initial begin

        // Initialize every vertex using both write lanes.
        @(negedge clk);

        for (int v = 0; v < NUM_VERTICES; v += 2) begin
            check_write("Memory initialization",
                        v, v + 1,
                        expected_data(v), expected_data(v + 1),
                        2'b11, 2'b11);
        end

        // Existing read tests.

        check_read("Different banks",
                   42, 47, 2'b11, 2'b11);

        check_read("Bank conflict",
                   42, 46, 2'b11, 2'b01);

        check_read("Retry stalled lane",
                   42, 46, 2'b10, 2'b10);

        check_read("Lane 0 only",
                   42, 47, 2'b01, 2'b01);

        check_read("Lane 1 only",
                   42, 47, 2'b10, 2'b10);

        check_read("Neither lane active",
                   42, 47, 2'b00, 2'b00);

        check_read("Same vertex",
                   42, 42, 2'b11, 2'b01);

        check_read("Consecutive read A",
                   0, 1, 2'b11, 2'b11);

        check_read("Consecutive read B",
                   3, 2, 2'b11, 2'b11);

        check_read("Consecutive read C",
                   13, 12, 2'b11, 2'b11);

        // New write tests.

        // Both lanes write to different banks.
        check_write("Parallel writes",
                    42, 47, 1000, 2000, 2'b11, 2'b11);

        check_read("Verify parallel writes",
                   42, 47, 2'b11, 2'b11);

        // Both lanes attempt to write to the same bank.
        check_write("Write bank conflict",
                    42, 46, 3000, 4000, 2'b11, 2'b01);

        // Verify that lane 0 succeeded.
        check_read("Verify accepted write",
                   42, 47, 2'b11, 2'b11);

        // Verify that the rejected write did not modify memory.
        check_read("Verify rejected write",
                   46, 47, 2'b11, 2'b11);

        // Retry the rejected write using lane 1.
        check_write("Retry stalled write",
                    42, 46, 3000, 4000, 2'b10, 2'b10);

        check_read("Verify retried write",
                   46, 47, 2'b11, 2'b11);

        // Both lanes attempt to write to the same vertex.
        check_write("Write same vertex",
                    42, 42, 5000, 6000, 2'b11, 2'b01);

        check_read("Verify same vertex write",
                   42, 47, 2'b11, 2'b11);

        // Only lane 0 is active.
        check_write("Write lane 0 only",
                    42, 47, 7000, 8000, 2'b01, 2'b01);

        check_read("Verify lane 0 write",
                   42, 47, 2'b11, 2'b11);

        // Neither write lane is active.
        check_write("Neither write lane active",
                    42, 47, 9000, 10000, 2'b00, 2'b00);

        check_read("Verify inactive writes",
                   42, 47, 2'b11, 2'b11);

        // Simultaneous reads and writes to different rows
        // within the same banks.
        write_addr[0] = VERTEX_BITS'(4);
        write_addr[1] = VERTEX_BITS'(5);
        vertex_write[0] = STATE_BITS'(11000);
        vertex_write[1] = STATE_BITS'(12000);
        write_valid = 2'b11;

        #1;

        if (write_ready !== 2'b11)
            $fatal(1, "Simultaneous read/write: Incorrect write_ready");

        check_read("Simultaneous reads and writes",
                   0, 1, 2'b11, 2'b11);

        expected_memory[4] = STATE_BITS'(11000);
        expected_memory[5] = STATE_BITS'(12000);
        write_valid = '0;

        check_read("Verify simultaneous writes",
                   4, 5, 2'b11, 2'b11);

        // Verify every stored vertex using both lanes.
        for (int v = 0; v < NUM_VERTICES; v += 2) begin
            check_read("Full memory verification",
                       v, v + 1, 2'b11, 2'b11);
        end

        read_valid = '0;
        write_valid = '0;

        $display("PASS: All vertex_state_dual tests passed.");
        $finish;

    end

    initial begin
        #100us;
        $fatal(1, "Simulation timed out");
    end

endmodule