module amo_alu #(
    parameter DATA_WIDTH = 32
) (
    input      [DATA_WIDTH-1:0] i_data_from_mem,
    input      [DATA_WIDTH-1:0] i_data_from_core,
    input      [3:0]            i_amo_op,
    output reg [DATA_WIDTH-1:0] o_amo_alu_result
);

    wire signed [DATA_WIDTH-1:0] s_data_from_mem  = i_data_from_mem;
    wire signed [DATA_WIDTH-1:0] s_data_from_core = i_data_from_core;

    always @(*) begin
        o_amo_alu_result = {DATA_WIDTH{1'b0}};
        case (i_amo_op)
            4'd0: o_amo_alu_result = i_data_from_core;
            4'd1: o_amo_alu_result = i_data_from_mem + i_data_from_core;
            4'd2: o_amo_alu_result = i_data_from_mem & i_data_from_core;
            4'd3: o_amo_alu_result = i_data_from_mem | i_data_from_core;
            4'd4: o_amo_alu_result = i_data_from_mem ^ i_data_from_core;
            4'd5: o_amo_alu_result = (s_data_from_mem > s_data_from_core) ? i_data_from_mem : i_data_from_core;
            4'd6: o_amo_alu_result = (s_data_from_mem < s_data_from_core) ? i_data_from_mem : i_data_from_core;
            4'd7: o_amo_alu_result = (i_data_from_mem < i_data_from_core) ? i_data_from_mem : i_data_from_core;
            4'd8: o_amo_alu_result = (i_data_from_mem > i_data_from_core) ? i_data_from_mem : i_data_from_core;
            default: o_amo_alu_result = {DATA_WIDTH{1'b0}};
        endcase
    end

endmodule
