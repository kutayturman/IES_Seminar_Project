module min_selector #(
    parameter int NUM_FIFO  = 4,
    parameter int FIFO_BITS = $clog2(NUM_FIFO),
    parameter int VERTEX_BITS = 11,
    parameter int DISTANCE_BITS = 32
)(
    input  logic [NUM_FIFO-1:0] valid,
    input  logic [NUM_FIFO*DISTANCE_BITS-1:0] distance,
    input  logic [NUM_FIFO*VERTEX_BITS-1:0] vertex_id,
    output logic [FIFO_BITS-1:0] selected_fifo,
    output logic [VERTEX_BITS-1:0] vertex_out,
    output logic [DISTANCE_BITS-1:0] distance_out,
    output logic valid_out
);

    localparam int STAGES = $clog2(NUM_FIFO);
    localparam int LEAVES = 1 << STAGES;

    typedef struct packed {
        logic valid;
        logic [DISTANCE_BITS-1:0] distance;
        logic [VERTEX_BITS-1:0] vertex;
        logic [FIFO_BITS-1:0] fifo;
    } candidate_t;

    candidate_t tree [STAGES + 1][LEAVES];

    always_comb begin
        for (int s = 0; s <= STAGES; s++) begin // Initialize all nodes in the tree to zero
            for (int i = 0; i < LEAVES; i++) begin
                tree[s][i] = '0;
            end
        end

        for (int i = 0; i < NUM_FIFO; i++) begin // Initialize the leaves of the tree with input candidates
            tree[0][i].valid    = valid[i];
            tree[0][i].distance = distance[i*DISTANCE_BITS +: DISTANCE_BITS];
            tree[0][i].vertex   = vertex_id[i*VERTEX_BITS +: VERTEX_BITS];
            tree[0][i].fifo     = FIFO_BITS'(i);
        end

        for (int s = 0; s < STAGES; s++) begin // Build the tree by selecting the minimum candidate from pairs of nodes
            for (int i = 0; i < (LEAVES >> (s + 1)); i++) begin // Each stage reduces the number of candidates by half
                tree[s+1][i] = select_min_candidate(tree[s][2*i], tree[s][2*i + 1]); // Select the minimum candidate from the two choices
            end
        end

        valid_out = tree[STAGES][0].valid;

        if (valid_out) begin // If the selected candidate is valid, output its details
            vertex_out   = tree[STAGES][0].vertex;
            distance_out = tree[STAGES][0].distance;
            selected_fifo = tree[STAGES][0].fifo;
        end else begin // If no valid candidate is found, output zeros
            vertex_out   = '0;
            distance_out = '0;
            selected_fifo = '0;
        end
    end

    function automatic candidate_t select_min_candidate(input candidate_t a, input candidate_t b);
        if (!a.valid) return b;
        if (!b.valid) return a;
        if (a.distance <= b.distance) return a;
        else return b;
    endfunction   
endmodule