
`timescale 1ns/1ps

module tb_neighbor_expander;

    localparam int NUM_VERTICES  = 1440;
    localparam int MAX_DEGREE   = 11;
    localparam string ADJ_FILE    = "adjacency1440.mem";
    localparam string DEGREE_FILE = "degree1440.mem";
    localparam int VERTEX_BITS = $clog2(NUM_VERTICES);
    localparam int DEGREE_W = $clog2(MAX_DEGREE + 1);
    localparam int SLOT_BITS = $clog2(MAX_DEGREE);

    localparam int NUM_ADJ_SLOTS = NUM_VERTICES * MAX_DEGREE;

    logic clk = 0;
    logic rst_n = 0;
    logic start = 0;
    logic [VERTEX_BITS-1:0] vertex_in;
    logic neighbor_ready = 0;
    logic neighbor_valid;
    logic busy;
    logic done;
    logic [VERTEX_BITS-1:0] neighbor_out;

    logic [VERTEX_BITS-1:0] expected_adj [0:NUM_ADJ_SLOTS-1];
    logic [DEGREE_W-1:0] expected_deg [0:NUM_VERTICES-1];

    // 100 MHz clock
    always #5 clk = ~clk;
    int s = 0;
    
    neighbor_expander dut(
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .vertex_in(vertex_in),
        .neighbor_ready(neighbor_ready),
        .neighbor_valid(neighbor_valid),
        .busy(busy),
        .done(done),
        .neighbor_out(neighbor_out)
    );

initial begin
    $readmemh("adjacency1440.mem", expected_adj);
    $readmemh("degree1440.mem", expected_deg);

    repeat (2) @(negedge clk);
    rst_n = 1;
    #1;

    neighbor_ready = 1;

    

    for (int v = 0; v < NUM_VERTICES; v++) begin
        s = 0;
        @(negedge clk);
        vertex_in = VERTEX_BITS'(v);
        start = 1'b1;

        @(negedge clk);
        start = 1'b0;

        do begin
            @(posedge clk);

            if (neighbor_valid && neighbor_ready) begin
                if (s >= expected_deg[v])
                    $fatal(1, "Too many neighbors: vertex=%0d", v);

                if (neighbor_out !== expected_adj[v * MAX_DEGREE + s])
                    $fatal(1, "Mismatch: vertex=%0d slot=%0d", v, s);

                s++;
            end

        end while (!done);

        if (s != expected_deg[v])
            $fatal(1,
                "Wrong neighbor count: vertex=%0d expected=%0d got=%0d",
                v, expected_deg[v], s);
    end

    $display("ALL TESTS PASSED");
    $finish;
end

endmodule
