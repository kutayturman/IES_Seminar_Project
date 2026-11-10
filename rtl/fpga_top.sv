
module fpga_top (
    input logic clk_12mhz
);

    // Clock Wizard
    logic clk_100mhz;
    logic clk_locked;

    // VIO controls
    logic vio_reset;
    logic vio_start;
    logic [10:0] vio_source;
    logic [10:0] vio_read_vertex;

    // Engine outputs
    logic [10:0] read_distance;
    logic busy;
    logic done_engine;
    logic done_latched;

    // Reset synchronization
    logic reset_request_n;
    logic [1:0] reset_sync = 2'b00;
    logic engine_rst_n;

    // Start pulse
    logic start_previous;
    logic start_pulse;

    logic counting;
    logic [31:0] elapsed_cycles;
    logic [31:0] completed_cycles;

    clk_wiz_0 clock_generator (
        .clk_in1(clk_12mhz),
        .clk_out1(clk_100mhz),
        .reset(1'b0),
        .locked(clk_locked)
    );

    assign reset_request_n = clk_locked && !vio_reset;

    always_ff @(posedge clk_100mhz or negedge reset_request_n) begin
        if (!reset_request_n)
            reset_sync <= 2'b00;
        else
            reset_sync <= {reset_sync[0], 1'b1};
    end

    assign engine_rst_n = reset_sync[1];

    assign start_pulse =
        vio_start && !start_previous &&
        !busy && !done_engine;

    // Control and cycle counter
    always_ff @(posedge clk_100mhz or negedge engine_rst_n) begin

        if (!engine_rst_n) begin
            start_previous   <= 1'b0;
            done_latched     <= 1'b0;
            counting         <= 1'b0;
            elapsed_cycles   <= 32'd0;
            completed_cycles <= 32'd0;
        end

        else begin

            start_previous <= vio_start;

            // New computation accepted
            if (start_pulse) begin
                done_latched     <= 1'b0;
                counting         <= 1'b1;
                elapsed_cycles   <= 32'd0;
                completed_cycles <= 32'd0;
            end

            // Computation finished
            else if (done_engine) begin
                done_latched <= 1'b1;

                if (counting) begin
                    counting         <= 1'b0;
                    completed_cycles <= elapsed_cycles;
                end
            end

            // Count active execution cycles
            else if (counting) begin
                elapsed_cycles <= elapsed_cycles + 1'b1;
            end

        end
    end

    relaxation_engine_bram #(
        .NUM_VERTICES(1440),
        .NUM_EDGES(15232),
        .DIST_W(11),
        .WEIGHT_W(4)
    ) engine (
        .clk(clk_100mhz),
        .rst_n(engine_rst_n),
        .start(start_pulse),
        .source(vio_source),
        .read_vertex(vio_read_vertex),
        .read_distance(read_distance),
        .busy(busy),
        .done(done_engine)
    );

    vio_0 virtual_io (
        .clk(clk_100mhz),
        // FPGA -> Vivado
        .probe_in0(busy),
        .probe_in1(done_latched),
        .probe_in2(read_distance),
        .probe_in3(clk_locked),
        .probe_in4(completed_cycles),
        // Vivado -> FPGA
        .probe_out0(vio_reset),
        .probe_out1(vio_start),
        .probe_out2(vio_source),
        .probe_out3(vio_read_vertex)
    );

endmodule
