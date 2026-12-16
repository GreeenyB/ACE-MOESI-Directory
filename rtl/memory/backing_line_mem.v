`timescale 1ns/1ps

// 128-bit 4-Beat Burst Backing Memory Slave (64B lines, byte-strobe writes).
// Uses 16 byte-wide synchronous M9K BRAM lanes so Quartus infers ALTSYNCRAM.
module backing_line_mem #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 128,
    parameter STRB_WIDTH = 16,
    parameter MEM_LINES  = 512,
    parameter LINE_BITS  = 9
)(
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire                  req_valid,
    output wire                  req_ready,
    input  wire                  req_we,
    input  wire [ADDR_WIDTH-1:0] req_addr,

    input  wire                  wvalid,
    output wire                  wready,
    input  wire [DATA_WIDTH-1:0] wdata,
    input  wire [STRB_WIDTH-1:0] wstrb,
    input  wire                  wlast,

    output wire                  rvalid,
    input  wire                  rready,
    output wire [DATA_WIDTH-1:0] rdata,
    output wire                  rlast
);

    localparam [1:0] M_IDLE  = 2'd0;
    localparam [1:0] M_WRITE = 2'd1;
    localparam [1:0] M_RD_1  = 2'd2;
    localparam [1:0] M_READ  = 2'd3;

    reg [1:0]           state;
    reg [LINE_BITS-1:0] line_idx;
    reg [1:0]           beat_cnt;

    assign req_ready = (state == M_IDLE);
    assign wready    = (state == M_WRITE);
    assign rvalid    = (state == M_READ);
    assign rlast     = (state == M_READ) && (beat_cnt == 2'd3);

    wire [LINE_BITS+1:0] cur_idx = (state == M_IDLE) ? {req_addr[6 +: LINE_BITS], 2'd0}
                                                     : {line_idx, beat_cnt};
    wire [LINE_BITS+1:0] rd_idx  = (state == M_READ && rready && beat_cnt != 2'd3)
                                   ? {line_idx, beat_cnt + 2'd1} : cur_idx;

    genvar b;
    generate
        for (b = 0; b < STRB_WIDTH; b = b + 1) begin : G_BYTE
            reg [7:0] mem [0:MEM_LINES*4-1];
            reg [7:0] q_byte;
            integer k;
            initial begin
                for (k = 0; k < MEM_LINES*4; k = k + 1)
                    mem[k] = k[7:0] ^ {b[3:0], b[3:0]};
            end
            always @(posedge clk) begin
                if ((state == M_WRITE) && wvalid && wstrb[b])
                    mem[cur_idx] <= wdata[b*8 +: 8];
                q_byte <= mem[rd_idx];
            end
            assign rdata[b*8 +: 8] = q_byte;
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= M_IDLE;
            line_idx <= {LINE_BITS{1'b0}};
            beat_cnt <= 2'd0;
        end else begin
            case (state)
                M_IDLE: begin
                    beat_cnt <= 2'd0;
                    if (req_valid) begin
                        line_idx <= req_addr[6 +: LINE_BITS];
                        state    <= req_we ? M_WRITE : M_RD_1;
                    end
                end
                M_WRITE: begin
                    if (wvalid) begin
                        if (wlast || (beat_cnt == 2'd3))
                            state <= M_IDLE;
                        else
                            beat_cnt <= beat_cnt + 2'd1;
                    end
                end
                M_RD_1: begin
                    // 1-cycle synchronous BRAM read pipeline before asserting rvalid
                    state <= M_READ;
                end
                M_READ: begin
                    if (rready) begin
                        if (beat_cnt == 2'd3)
                            state <= M_IDLE;
                        else
                            beat_cnt <= beat_cnt + 2'd1;
                    end
                end
                default: state <= M_IDLE;
            endcase
        end
    end

endmodule
