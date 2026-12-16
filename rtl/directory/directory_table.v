`timescale 1ns/1ps

// 4-way set-associative sparse directory (Control.txt: 64*NUM_CORES entries,
// 64B cache lines, explicit valid/tag/sharers/owner_valid/owner/PLRU).
// Sync lookup on lookup_en hides BRAM/LUTRAM read latency in IDLE->LOOKUP.
module directory_table #(
    parameter NUM_CORES   = 4,
    parameter ADDR_WIDTH  = 32,
    parameter OFFSET_BITS = 6,
    parameter WAYS        = 4,
    parameter ENTRIES     = 64 * NUM_CORES,
    parameter SETS        = ENTRIES / WAYS,
    parameter INDEX_BITS  = ((SETS > 1   ? 1 : 0) + (SETS > 2   ? 1 : 0) + (SETS > 4   ? 1 : 0) +
                             (SETS > 8   ? 1 : 0) + (SETS > 16  ? 1 : 0) + (SETS > 32  ? 1 : 0) +
                             (SETS > 64  ? 1 : 0) + (SETS > 128 ? 1 : 0) + (SETS > 256 ? 1 : 0)),
    parameter TAG_W       = ADDR_WIDTH - OFFSET_BITS - INDEX_BITS,
    parameter OWNER_W     = ((NUM_CORES > 1 ? 1 : 0) + (NUM_CORES > 2 ? 1 : 0) +
                             (NUM_CORES > 4 ? 1 : 0) + (NUM_CORES > 8 ? 1 : 0) +
                             (NUM_CORES > 16 ? 1 : 0))
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // Synchronous read launched one cycle before S_LOOKUP
    input  wire                  lookup_en,
    input  wire [TAG_W-1:0]      lookup_tag,
    input  wire [INDEX_BITS-1:0] lookup_set,

    // Resolved hit / victim outputs (valid during S_LOOKUP)
    output reg                   hit,
    output reg  [1:0]            sel_way,
    output reg                   sel_valid,
    output reg  [TAG_W-1:0]      sel_tag,
    output reg  [NUM_CORES-1:0]  sel_sharers,
    output reg                   sel_owner_valid,
    output reg  [OWNER_W-1:0]    sel_owner_id,

    // Synchronous update (write-through to targeted way + Tree-PLRU)
    input  wire                  upd_en,
    input  wire [1:0]            upd_way,
    input  wire [INDEX_BITS-1:0] upd_set,
    input  wire                  upd_valid,
    input  wire [TAG_W-1:0]      upd_tag,
    input  wire [NUM_CORES-1:0]  upd_sharers,
    input  wire                  upd_owner_valid,
    input  wire [OWNER_W-1:0]    upd_owner_id
);

    localparam META_W = TAG_W + NUM_CORES + 1 + OWNER_W;

    // Packed valid & 3-bit Tree-PLRU reset cleanly in 1 cycle; payload omits reset for RAM inference
    reg [SETS-1:0]   valid_w0, valid_w1, valid_w2, valid_w3;
    reg [SETS-1:0]   plru_b0, plru_b1, plru_b2;
    reg [META_W-1:0] meta_w0 [0:SETS-1];
    reg [META_W-1:0] meta_w1 [0:SETS-1];
    reg [META_W-1:0] meta_w2 [0:SETS-1];
    reg [META_W-1:0] meta_w3 [0:SETS-1];

    reg [3:0]        q_valid;
    reg [2:0]        q_plru;
    reg [TAG_W-1:0]  q_tag;
    reg [META_W-1:0] q_meta0, q_meta1, q_meta2, q_meta3;
    reg              cmp_en;

    wire [META_W-1:0] upd_meta = {upd_owner_id, upd_owner_valid, upd_sharers, upd_tag};
    wire       hit_w0      = q_valid[0] && (q_meta0[TAG_W-1:0] == q_tag);
    wire       hit_w1      = q_valid[1] && (q_meta1[TAG_W-1:0] == q_tag);
    wire       hit_w2      = q_valid[2] && (q_meta2[TAG_W-1:0] == q_tag);
    wire       hit_w3      = q_valid[3] && (q_meta3[TAG_W-1:0] == q_tag);
    wire [1:0] plru_victim = q_plru[0] ? (q_plru[2] ? 2'd3 : 2'd2) : (q_plru[1] ? 2'd1 : 2'd0);

    reg              hit_c, sel_valid_c;
    reg [1:0]        sel_way_c;
    reg [META_W-1:0] sel_meta_comb;

    always @* begin
        hit_c = hit_w0 | hit_w1 | hit_w2 | hit_w3;
        if (hit_c) begin
            if      (hit_w0) sel_way_c = 2'd0;
            else if (hit_w1) sel_way_c = 2'd1;
            else if (hit_w2) sel_way_c = 2'd2;
            else             sel_way_c = 2'd3;
        end else begin
            if      (!q_valid[0]) sel_way_c = 2'd0;
            else if (!q_valid[1]) sel_way_c = 2'd1;
            else if (!q_valid[2]) sel_way_c = 2'd2;
            else if (!q_valid[3]) sel_way_c = 2'd3;
            else                  sel_way_c = plru_victim;
        end

        case (sel_way_c)
            2'd0: begin sel_valid_c = q_valid[0]; sel_meta_comb = q_meta0; end
            2'd1: begin sel_valid_c = q_valid[1]; sel_meta_comb = q_meta1; end
            2'd2: begin sel_valid_c = q_valid[2]; sel_meta_comb = q_meta2; end
            2'd3: begin sel_valid_c = q_valid[3]; sel_meta_comb = q_meta3; end
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_w0        <= {SETS{1'b0}};
            valid_w1        <= {SETS{1'b0}};
            valid_w2        <= {SETS{1'b0}};
            valid_w3        <= {SETS{1'b0}};
            plru_b0         <= {SETS{1'b0}};
            plru_b1         <= {SETS{1'b0}};
            plru_b2         <= {SETS{1'b0}};
            q_valid         <= 4'b0000;
            q_plru          <= 3'b000;
            q_tag           <= {TAG_W{1'b0}};
            cmp_en          <= 1'b0;
            hit             <= 1'b0;
            sel_way         <= 2'd0;
            sel_valid       <= 1'b0;
            sel_tag         <= {TAG_W{1'b0}};
            sel_sharers     <= {NUM_CORES{1'b0}};
            sel_owner_valid <= 1'b0;
            sel_owner_id    <= {OWNER_W{1'b0}};
        end else begin
            cmp_en <= lookup_en;
            if (lookup_en) begin
                q_valid <= {valid_w3[lookup_set], valid_w2[lookup_set], valid_w1[lookup_set], valid_w0[lookup_set]};
                q_plru  <= {plru_b2[lookup_set], plru_b1[lookup_set], plru_b0[lookup_set]};
                q_tag   <= lookup_tag;
            end
            if (cmp_en) begin
                hit             <= hit_c;
                sel_way         <= sel_way_c;
                sel_valid       <= sel_valid_c;
                sel_tag         <= sel_meta_comb[TAG_W-1:0];
                sel_sharers     <= sel_meta_comb[TAG_W +: NUM_CORES];
                sel_owner_valid <= sel_meta_comb[TAG_W + NUM_CORES];
                sel_owner_id    <= sel_meta_comb[TAG_W + NUM_CORES + 1 +: OWNER_W];
            end
            if (upd_en) begin
                case (upd_way)
                    2'd0: valid_w0[upd_set] <= upd_valid;
                    2'd1: valid_w1[upd_set] <= upd_valid;
                    2'd2: valid_w2[upd_set] <= upd_valid;
                    2'd3: valid_w3[upd_set] <= upd_valid;
                endcase
                if (upd_valid) begin
                    case (upd_way)
                        2'd0: begin plru_b0[upd_set] <= 1'b1; plru_b1[upd_set] <= 1'b1; end
                        2'd1: begin plru_b0[upd_set] <= 1'b1; plru_b1[upd_set] <= 1'b0; end
                        2'd2: begin plru_b0[upd_set] <= 1'b0; plru_b2[upd_set] <= 1'b1; end
                        2'd3: begin plru_b0[upd_set] <= 1'b0; plru_b2[upd_set] <= 1'b0; end
                    endcase
                end
            end
        end
    end

    always @(posedge clk) begin
        if (lookup_en) begin
            q_meta0 <= meta_w0[lookup_set];
            q_meta1 <= meta_w1[lookup_set];
            q_meta2 <= meta_w2[lookup_set];
            q_meta3 <= meta_w3[lookup_set];
        end
        if (upd_en) begin
            case (upd_way)
                2'd0: meta_w0[upd_set] <= upd_meta;
                2'd1: meta_w1[upd_set] <= upd_meta;
                2'd2: meta_w2[upd_set] <= upd_meta;
                2'd3: meta_w3[upd_set] <= upd_meta;
            endcase
        end
    end

endmodule
