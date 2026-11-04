`timescale 1ns / 1ps

module tb_relaxation_engine_bram;

    logic clk;
    logic rst_n;
    logic start;
    logic [3:0] source;
    logic [3:0] read_vertex;
    logic [7:0] read_distance;
    logic busy;
    logic done;

    relaxation_engine_bram dut (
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

    int distance [0:15] = '{
        9, 11, 17, 15,
        8,  7,  8, 13,
        10,  5,  4,  6,
        13,  4,  1,  0
    };

    int cycle_count = 0;

    always @(posedge clk) begin
        if (!rst_n)
            cycle_count <= 0;
        else if (start && !busy)
            cycle_count <= 0;
        else if (busy)
            cycle_count <= cycle_count + 1;
    end

    initial begin
        rst_n = 0;
        start = 0;
        source = 4'd15;
        read_vertex = 4'd0;

        #20;
        rst_n = 1;

        #10;
        source = 4'd15; // Set source vertex to 15
        start = 1; // Start the relaxation process
        #10;
        start = 0; // Deassert start

        fork : completion_wait
            begin
                wait(done);
            end

            begin
                repeat (2000) @(posedge clk);
                $fatal(1, "Timeout: Engine did not finish!");
            end
        join_any

        disable completion_wait;

        #1;
        $display("Execution cycles: %0d", cycle_count);

        for (int i = 0; i < 16; i++) begin
            @(negedge clk);
            read_vertex = i;

            @(posedge clk);
            #1;

            if (read_distance !== distance[i]) begin
                $fatal(1,
                    "Vertex %0d: Expected %0d, got %0d",
                    i, distance[i], read_distance);
            end
            else begin
                $display(
                    "Vertex %0d: Correct distance %0d",
                    i, read_distance);
            end
        end

        $finish;
    end

endmodule