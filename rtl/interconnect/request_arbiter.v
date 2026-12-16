module request_arbiter #(
    parameter NUM_CORES = 4,
    parameter PTR_W     = ((NUM_CORES > 1 ? 1 : 0) + (NUM_CORES > 2 ? 1 : 0) + (NUM_CORES > 4 ? 1 : 0) + (NUM_CORES > 8 ? 1 : 0) + (NUM_CORES > 16 ? 1 : 0))
)(
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 ack,
    input  wire [NUM_CORES-1:0] req,
    output wire [NUM_CORES-1:0] grant,
    output wire                 grant_valid
);

    reg  [NUM_CORES-1:0] mask_q;
    wire [NUM_CORES-1:0] one_vec        = {{(NUM_CORES-1){1'b0}}, 1'b1};
    wire [NUM_CORES-1:0] req_masked     = req & mask_q;
    wire [NUM_CORES-1:0] grant_masked   = req_masked & (~req_masked + one_vec);
    wire [NUM_CORES-1:0] grant_unmasked = req & (~req + one_vec);
    wire [NUM_CORES-1:0] next_mask      = ~(grant | (grant - one_vec));

    assign grant_valid = |req;
    assign grant       = (|req_masked) ? grant_masked : grant_unmasked;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            mask_q <= {NUM_CORES{1'b1}};
        else if (ack && grant_valid)
            mask_q <= next_mask;
    end

endmodule
