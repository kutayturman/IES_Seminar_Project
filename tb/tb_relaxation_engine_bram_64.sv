`timescale 1ns / 1ps

module tb_relaxation_engine_bram_64;
    localparam int NUM_VERTICES = 64;
    localparam int NUM_EDGES    = 224;
    localparam int DIST_W       = 8;
    localparam int WEIGHT_W     = 4;
    localparam int VERTEX_W     = $clog2(NUM_VERTICES);
    localparam int MAX_CYCLES   = 20000;

    logic clk = 1'b0;
    always #5 clk = ~clk;

    logic rst_n;
    logic start;
    logic [VERTEX_W-1:0] source;
    logic [VERTEX_W-1:0] read_vertex;
    logic [DIST_W-1:0] read_distance;
    logic busy;
    logic done;

    logic [DIST_W-1:0] expected [0:NUM_VERTICES*NUM_VERTICES-1];
    int total_checks;

    relaxation_engine_bram #(
        .NUM_VERTICES(NUM_VERTICES),
        .NUM_EDGES(NUM_EDGES),
        .DIST_W(DIST_W),
        .WEIGHT_W(WEIGHT_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .source(source),
        .read_vertex(read_vertex),
        .read_distance(read_distance),
        .busy(busy),
        .done(done)
    );

    initial begin
        $readmemh("graph64_expected.mem", expected);
    end

    task automatic run_case(input int s);
        int cycles;
        int index;
        begin
            @(negedge clk);
            source = VERTEX_W'(s);
            start  = 1'b1;
            @(negedge clk);
            start  = 1'b0;

            cycles = 0;
            while (!done && cycles < MAX_CYCLES) begin
                @(posedge clk);
                #1;
                cycles++;
            end
            if (!done)
                $fatal(1, "Timeout for source %0d after %0d cycles", s, cycles);
            if (busy)
                $fatal(1, "busy still high when done asserted for source %0d", s);

            for (int v = 0; v < NUM_VERTICES; v++) begin
                @(negedge clk);
                read_vertex = VERTEX_W'(v);
                @(posedge clk);
                #1;
                index = s * NUM_VERTICES + v;
                if (read_distance !== expected[index])
                    $fatal(1,
                        "Mismatch: source=%0d vertex=%0d expected=%0d actual=%0d",
                        s, v, expected[index], read_distance);
                total_checks++;
            end
            $display("PASS source=%0d, checked %0d destinations, execution wait=%0d cycles",
                     s, NUM_VERTICES, cycles);
        end
    endtask

    initial begin
        rst_n = 1'b0;
        start = 1'b0;
        source = '0;
        read_vertex = '0;
        total_checks = 0;

        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        for (int s = 0; s < NUM_VERTICES; s++) begin
            run_case(s);
        end

        $display("PASS: %0d/%0d distances matched for all %0d sources (no reset between runs)",
                 total_checks, NUM_VERTICES*NUM_VERTICES, NUM_VERTICES);
        $finish;
    end
endmodule
