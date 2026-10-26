`timescale 1ns / 1ps

module tb_relaxation_engine;

    logic clk;
    logic rst_n;
    logic start;
    logic [3:0] source;
    logic [3:0] read_vertex;
    logic [7:0] read_distance;
    logic busy;
    logic done;

    relaxation_engine dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .source(source),
        .read_vertex(read_vertex),
        .read_distance(read_distance),
        .busy(busy),
        .done(done)

    );

    initial clk = 0;
    always #5 clk = ~clk;

    int distance [0:15] = '{0, 6, 13, 14, 1, 2, 4, 12, 3, 4, 8, 10, 8, 5, 8, 9};

    initial begin
        rst_n = 0;
        start = 0;
        source = 4'd0;
        read_vertex = 4'd0;

        #20;
        rst_n = 1;

        #10;
        source = 4'd0; // Set source vertex to 0
        start = 1; // Start the relaxation process
        #10;
        start = 0; // Deassert start

        fork : completion_wait
            begin
                wait(done);
            end

            begin
                repeat (500) @(posedge clk);
                $fatal(1, "Timeout: Engine did not finish!");
            end
        join_any

        disable completion_wait;

        // Read distances for all vertices
        for (int i = 0; i < 16; i++) begin
            read_vertex = i;
            #1; // Wait for read_distance to stabilize
            if (read_distance !== distance[i]) begin
                $error("Error: Expected distance to vertex %0d is %0d, but got %0d", i, distance[i], read_distance);
            end
            else begin
                $display("Distance to vertex %0d is correct: %0d", i, read_distance);
            end
        end

        $finish;

    end

endmodule