module atomic_decoder (
    input            AtomicOp,
    input      [4:0] funct5,
    output reg       amo,
    output reg [3:0] amo_op,
    output reg       lr,
    output reg       sc
);

    always @(*) begin
        amo    = 1'b0;
        amo_op = 4'b0000;
        lr     = 1'b0;
        sc     = 1'b0;

        if (AtomicOp) begin
            case (funct5)
                5'b00010: begin
                    lr = 1'b1;
                end
                5'b00011: begin
                    sc = 1'b1;
                end
                5'b00001: begin
                    amo    = 1'b1;
                    amo_op = 4'd0;
                end
                5'b00000: begin
                    amo    = 1'b1;
                    amo_op = 4'd1;
                end
                5'b01100: begin
                    amo    = 1'b1;
                    amo_op = 4'd2;
                end
                5'b01000: begin
                    amo    = 1'b1;
                    amo_op = 4'd3;
                end
                5'b00100: begin
                    amo    = 1'b1;
                    amo_op = 4'd4;
                end
                5'b10100: begin
                    amo    = 1'b1;
                    amo_op = 4'd5;
                end
                5'b10000: begin
                    amo    = 1'b1;
                    amo_op = 4'd6;
                end
                5'b11000: begin
                    amo    = 1'b1;
                    amo_op = 4'd7;
                end
                5'b11100: begin
                    amo    = 1'b1;
                    amo_op = 4'd8;
                end
                default: begin
                    amo    = 1'b0;
                    amo_op = 4'b0000;
                    lr     = 1'b0;
                    sc     = 1'b0;
                end
            endcase
        end
    end

endmodule
