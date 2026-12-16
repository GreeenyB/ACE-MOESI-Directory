`timescale 1ns/1ps

// Compact 4-Core MOESI BIST Exerciser (64B-line, 4-way set-conflict & C2C test).
module bist_exerciser #(
    parameter NUM_CORES  = 4,
    parameter ADDR_WIDTH = 32,
    parameter CPU_DATA_W = 32
)(
    input  wire                             clk,
    input  wire                             rst_n,
    input  wire                             start_i,

    output reg  [NUM_CORES-1:0]             cmd_valid_o,
    input  wire [NUM_CORES-1:0]             cmd_ready_i,
    output reg  [NUM_CORES*3-1:0]           cmd_op_o,
    output reg  [NUM_CORES*ADDR_WIDTH-1:0]  cmd_addr_o,
    output reg  [NUM_CORES*CPU_DATA_W-1:0]  cmd_wdata_o,
    input  wire [NUM_CORES-1:0]             cmd_done_i,
    input  wire [NUM_CORES*CPU_DATA_W-1:0]  cmd_rdata_i,
    input  wire [NUM_CORES-1:0]             cmd_err_i,

    output reg                              bist_done_o,
    output reg                              bist_pass_o,
    output reg                              bist_err_o
);

    localparam [1:0] B_IDLE  = 2'd0;
    localparam [1:0] B_ISSUE = 2'd1;
    localparam [1:0] B_WAIT  = 2'd2;
    localparam [1:0] B_DONE  = 2'd3;

    reg [1:0] b_state;
    reg [3:0] step;
    reg       err_flag;

    reg [1:0]            s_core;
    reg [2:0]            s_op;
    reg [ADDR_WIDTH-1:0] s_addr;
    reg [CPU_DATA_W-1:0] s_wdata;
    reg [CPU_DATA_W-1:0] s_exp;
    reg                  s_chk;

    always @* begin
        s_core  = 2'd0;
        s_op    = 3'd0;
        s_addr  = 32'h00000100;
        s_wdata = 32'd0;
        s_exp   = 32'd0;
        s_chk   = 1'b0;

        case (step)
            4'd0:  begin s_core = 2'd0; s_op = 3'd0; s_addr = 32'h00000100; s_chk = 1'b1; s_exp = 32'h23320110; end // I->E cold read
            4'd1:  begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000100; s_wdata = 32'hDEADBEEF; end               // E->M silent write
            4'd2:  begin s_core = 2'd1; s_op = 3'd0; s_addr = 32'h00000100; s_chk = 1'b1; s_exp = 32'hDEADBEEF; end // M->O + I->S C2C
            4'd3:  begin s_core = 2'd2; s_op = 3'd0; s_addr = 32'h00000104; s_chk = 1'b1; s_exp = 32'h67764554; end // Word 1 of 64B line
            4'd4:  begin s_core = 2'd2; s_op = 3'd2; s_addr = 32'h00000104; s_wdata = 32'hCAFE0002; end               // S->M CleanUnique + PassDirty
            4'd5:  begin s_core = 2'd1; s_op = 3'd0; s_addr = 32'h00000100; s_chk = 1'b1; s_exp = 32'hDEADBEEF; end // Preserves word 0
            4'd6:  begin s_core = 2'd3; s_op = 3'd2; s_addr = 32'h0000013C; s_wdata = 32'hABCD1234; end               // Beat 3 word 3 ReadUnique
            4'd7:  begin s_core = 2'd0; s_op = 3'd0; s_addr = 32'h00000104; s_chk = 1'b1; s_exp = 32'hCAFE0002; end // M->O C2C check
            4'd8:  begin s_core = 2'd3; s_op = 3'd3; s_addr = 32'h00000100; end                                       // O->I WriteBack (C0 stays S)
            4'd9:  begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000000; s_wdata = 32'h11110000; end               // Fill 4-way set 0 way 0
            4'd10: begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000400; s_wdata = 32'h11110001; end               // Fill set 0 way 1
            4'd11: begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000800; s_wdata = 32'h11110002; end               // Fill set 0 way 2
            4'd12: begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000C00; s_wdata = 32'h11110003; end               // Fill set 0 way 3
            4'd13: begin s_core = 2'd0; s_op = 3'd0; s_addr = 32'h00001000; s_chk = 1'b0; end                         // L1D conflict WB (0x0000->mem)
            4'd14: begin s_core = 2'd1; s_op = 3'd0; s_addr = 32'h00000000; s_chk = 1'b1; s_exp = 32'h11110000; end // Verify WB reached memory
            4'd15: begin s_core = 2'd2; s_op = 3'd0; s_addr = 32'h0000013C; s_chk = 1'b1; s_exp = 32'hABCD1234; end // Final C2C/mem integrity
        endcase
    end

    integer ci;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            b_state     <= B_IDLE;
            step        <= 4'd0;
            err_flag    <= 1'b0;
            cmd_valid_o <= {NUM_CORES{1'b0}};
            cmd_op_o    <= {(NUM_CORES*3){1'b0}};
            cmd_addr_o  <= {(NUM_CORES*ADDR_WIDTH){1'b0}};
            cmd_wdata_o <= {(NUM_CORES*CPU_DATA_W){1'b0}};
            bist_done_o <= 1'b0;
            bist_pass_o <= 1'b0;
            bist_err_o  <= 1'b0;
        end else begin
            case (b_state)
                B_IDLE: begin
                    cmd_valid_o <= {NUM_CORES{1'b0}};
                    if (start_i) begin
                        step        <= 4'd0;
                        err_flag    <= 1'b0;
                        bist_done_o <= 1'b0;
                        bist_pass_o <= 1'b0;
                        bist_err_o  <= 1'b0;
                        b_state     <= B_ISSUE;
                    end
                end

                B_ISSUE: begin
                    for (ci = 0; ci < NUM_CORES; ci = ci + 1) begin
                        cmd_valid_o[ci] <= (ci[1:0] == s_core) && !(cmd_valid_o[s_core] && cmd_ready_i[s_core]);
                        cmd_op_o[ci*3 +: 3]                  <= s_op;
                        cmd_addr_o[ci*ADDR_WIDTH +: ADDR_WIDTH] <= s_addr;
                        cmd_wdata_o[ci*CPU_DATA_W +: CPU_DATA_W] <= s_wdata;
                    end
                    if (cmd_valid_o[s_core] && cmd_ready_i[s_core]) begin
                        cmd_valid_o <= {NUM_CORES{1'b0}};
                        b_state     <= B_WAIT;
                    end
                end

                B_WAIT: begin
                    if (cmd_done_i[s_core]) begin
                        if (cmd_err_i[s_core] ||
                            (s_chk && (cmd_rdata_i[s_core*CPU_DATA_W +: CPU_DATA_W] != s_exp)))
                            err_flag <= 1'b1;

                        if (step == 4'd15)
                            b_state <= B_DONE;
                        else begin
                            step    <= step + 4'd1;
                            b_state <= B_ISSUE;
                        end
                    end
                end

                B_DONE: begin
                    bist_done_o <= 1'b1;
                    bist_pass_o <= ~err_flag;
                    bist_err_o  <= err_flag;
                end
            endcase
        end
    end

endmodule
