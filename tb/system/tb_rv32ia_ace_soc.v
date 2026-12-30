`timescale 1ns/1ps

// System integration testbench: 4-Core RV32IA + AMBA 4 ACE MOESI Sparse Directory + Shared Non-Inclusive L2 + AXI4 256 KiB RAM.
// Runs a real 4-core RV32IA program (atomic AMOADD.W counter + shared flag + false-sharing words + MMIO signature).
module tb_rv32ia_ace_soc;

    localparam integer NUM_CORES = 4;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    initial forever #6.25 clk = ~clk; // 80 MHz

    // 32-bit AXI4-Full wires (L2 <-> 256 KiB RAM)
    wire [31:0] awaddr, wdata, araddr, rdata;
    wire [7:0]  awlen, arlen;
    wire [2:0]  awsize, arsize;
    wire [1:0]  awburst, bresp, arburst, rresp;
    wire [3:0]  wstrb;
    wire        awvalid, awready, wlast, wvalid, wready, bvalid, bready;
    wire        arvalid, arready, rlast, rvalid, rready;

    wire        sig_done, protocol_fault;
    wire [31:0] sig_pass, sig_fail_code, sig_core_done_mask, sig_checksum;
    wire [NUM_CORES-1:0] core_halted, core_fault;

    rv32ia_ace_soc_top #(.NUM_CORES(NUM_CORES)) u_soc (
        .clk                  (clk),
        .rst_n                (rst_n),
        .m_axi_awaddr         (awaddr),
        .m_axi_awlen          (awlen),
        .m_axi_awsize         (awsize),
        .m_axi_awburst        (awburst),
        .m_axi_awvalid        (awvalid),
        .m_axi_awready        (awready),
        .m_axi_wdata          (wdata),
        .m_axi_wstrb          (wstrb),
        .m_axi_wlast          (wlast),
        .m_axi_wvalid         (wvalid),
        .m_axi_wready         (wready),
        .m_axi_bresp          (bresp),
        .m_axi_bvalid         (bvalid),
        .m_axi_bready         (bready),
        .m_axi_araddr         (araddr),
        .m_axi_arlen          (arlen),
        .m_axi_arsize         (arsize),
        .m_axi_arburst        (arburst),
        .m_axi_arvalid        (arvalid),
        .m_axi_arready        (arready),
        .m_axi_rdata          (rdata),
        .m_axi_rresp          (rresp),
        .m_axi_rlast          (rlast),
        .m_axi_rvalid         (rvalid),
        .m_axi_rready         (rready),
        .sig_done_o           (sig_done),
        .sig_pass_o           (sig_pass),
        .sig_fail_code_o      (sig_fail_code),
        .sig_core_done_mask_o (sig_core_done_mask),
        .sig_checksum_o       (sig_checksum),
        .protocol_fault_o     (protocol_fault),
        .core_halted_o        (core_halted),
        .core_fault_o         (core_fault)
    );

    // ---- Behavioral 256 KiB AXI4-Full RAM Slave (65,536 words) -------------
    reg [31:0] ram [0:65535];

    reg [1:0]  ax_st;
    reg [15:0] ax_widx;
    reg [7:0]  ax_cnt, ax_len;
    localparam [1:0] AX_IDLE = 2'd0, AX_W = 2'd1, AX_B = 2'd2, AX_R = 2'd3;

    assign awready = (ax_st == AX_IDLE);
    assign arready = (ax_st == AX_IDLE) && !awvalid;
    assign wready  = (ax_st == AX_W);
    assign bvalid  = (ax_st == AX_B);
    assign bresp   = 2'b00;
    assign rvalid  = (ax_st == AX_R);
    assign rresp   = 2'b00;
    assign rlast   = (ax_st == AX_R) && (ax_cnt == ax_len);
    assign rdata   = ram[ax_widx];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ax_st   <= AX_IDLE;
            ax_widx <= 16'd0;
            ax_cnt  <= 8'd0;
            ax_len  <= 8'd0;
        end else begin
            case (ax_st)
                AX_IDLE: begin
                    ax_cnt <= 8'd0;
                    if (awvalid) begin
                        ax_widx <= awaddr[17:2];
                        ax_len  <= awlen;
                        ax_st   <= AX_W;
                    end else if (arvalid) begin
                        ax_widx <= araddr[17:2];
                        ax_len  <= arlen;
                        ax_st   <= AX_R;
                    end
                end
                AX_W: begin
                    if (wvalid) begin
                        if (wstrb[0]) ram[ax_widx][7:0]   <= wdata[7:0];
                        if (wstrb[1]) ram[ax_widx][15:8]  <= wdata[15:8];
                        if (wstrb[2]) ram[ax_widx][23:16] <= wdata[23:16];
                        if (wstrb[3]) ram[ax_widx][31:24] <= wdata[31:24];
                        if (wlast || ax_cnt == ax_len) begin
                            ax_st <= AX_B;
                        end else begin
                            ax_cnt  <= ax_cnt + 8'd1;
                            ax_widx <= ax_widx + 16'd1;
                        end
                    end
                end
                AX_B: begin
                    if (bready) ax_st <= AX_IDLE;
                end
                AX_R: begin
                    if (rready) begin
                        if (ax_cnt == ax_len) begin
                            ax_st <= AX_IDLE;
                        end else begin
                            ax_cnt  <= ax_cnt + 8'd1;
                            ax_widx <= ax_widx + 16'd1;
                        end
                    end
                end
                default: ax_st <= AX_IDLE;
            endcase
        end
    end

    // ---- RV32IA Mini-Assembler Helpers (for clean 4-core coherence test) ---
    function [31:0] rv_lui; input [4:0] rd; input [19:0] imm20;
        rv_lui = {imm20, rd, 7'b0110111};
    endfunction
    function [31:0] rv_addi; input [4:0] rd, rs1; input integer imm;
        rv_addi = {imm[11:0], rs1, 3'b000, rd, 7'b0010011};
    endfunction
    function [31:0] rv_lw; input [4:0] rd, rs1; input integer imm;
        rv_lw = {imm[11:0], rs1, 3'b010, rd, 7'b0000011};
    endfunction
    function [31:0] rv_sw; input [4:0] rs2, rs1; input integer imm;
        rv_sw = {imm[11:5], rs2, rs1, 3'b010, imm[4:0], 7'b0100011};
    endfunction
    function [31:0] rv_amoadd_w; input [4:0] rd, rs2, rs1;
        rv_amoadd_w = {5'b00000, 1'b0, 1'b0, rs2, rs1, 3'b010, rd, 7'b0101111};
    endfunction
    function [31:0] rv_bne; input [4:0] rs1, rs2; input integer off;
        rv_bne = {off[12], off[10:5], rs2, rs1, 3'b001, off[4:1], off[11], 7'b1100011};
    endfunction
    function [31:0] rv_jal; input [4:0] rd; input integer off;
        rv_jal = {off[20], off[10:1], off[11], off[19:12], rd, 7'b1101111};
    endfunction

    // Shared addresses (same 64B line 0x00020000 tests false sharing + atomics!)
    //   0x00020000: shared atomic counter (all 4 cores AMOADD.W +10 -> final 40)
    //   0x00020004..0x00020010: per-core slot = 0x11110000 + core_id * 0x100
    // MMIO:
    //   0x00030100: SIG_DONE, 0x00030104: SIG_PASS, 0x00030110: CORE_DONE_MASK, 0x0003011C: CHECKSUM
    integer i, cid, p, cyc, errs;
    integer snoop_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) snoop_cnt <= 0;
        else begin
            for (i = 0; i < NUM_CORES; i = i + 1) begin
                if (u_soc.acvalid[i] && u_soc.acready[i])
                    snoop_cnt <= snoop_cnt + 1;
                if (u_soc.arvalid[i] && u_soc.arready[i])
                    $display("[AR @ %0t] c=%0d id=%0d addr=0x%08x snoop=%b len=%0d size=%0d burst=%b dom=%b",
                             $time, i, u_soc.arid[i*4+:4], u_soc.araddr[i*32+:32],
                             u_soc.arsnoop[i*4+:4], u_soc.arlen[i*8+:8], u_soc.arsize[i*3+:3],
                             u_soc.arburst[i*2+:2], u_soc.ardomain[i*2+:2]);
                if (u_soc.awvalid[i] && u_soc.awready[i])
                    $display("[AW @ %0t] c=%0d id=%0d addr=0x%08x snoop=%b len=%0d size=%0d burst=%b dom=%b",
                             $time, i, u_soc.awid[i*4+:4], u_soc.awaddr[i*32+:32],
                             u_soc.awsnoop[i*3+:3], u_soc.awlen[i*8+:8], u_soc.awsize[i*3+:3],
                             u_soc.awburst[i*2+:2], u_soc.awdomain[i*2+:2]);
                if (u_soc.core_fault_o[i])
                    $display("[CFAULT @ %0t] c=%0d", $time, i);
            end
            if (u_soc.protocol_fault_o && !u_soc.u_dir_ctrl.tx_fault) ;
        end
    end

    initial begin
        errs = 0;
        for (i = 0; i < 65536; i = i + 1)
            ram[i] = 32'h0000_0013; // NOP

        // Clear shared data region 0x00020000..0x000200FF
        for (i = (32'h00020000 >> 2); i < (32'h00020100 >> 2); i = i + 1)
            ram[i] = 32'd0;

        // Program each core at 0x00000000 + cid * 0x2000
        for (cid = 0; cid < NUM_CORES; cid = cid + 1) begin
            p = (cid * 32'h2000) >> 2;
            ram[p] = rv_lui(5'd1, 20'h00020);          p = p + 1; // x1 = 0x00020000 (shared line)
            ram[p] = rv_lui(5'd2, 20'h00030);          p = p + 1; // x2 = 0x00030000 (MMIO base)
            ram[p] = rv_addi(5'd3, 5'd0, 10);          p = p + 1; // x3 = 10
            ram[p] = rv_amoadd_w(5'd4, 5'd3, 5'd1);    p = p + 1; // [0x20000] += 10 (atomic!)
            ram[p] = rv_addi(5'd5, 5'd0, 32'h11 + cid);p = p + 1; // x5 = 0x11 + cid
            ram[p] = rv_sw(5'd5, 5'd1, 4 + cid*4);     p = p + 1; // [0x20004 + cid*4] = 0x11+cid (false sharing!)
            ram[p] = rv_addi(5'd6, 5'd0, (1 << cid));  p = p + 1; // x6 = core done bit
            ram[p] = rv_sw(5'd6, 5'd2, 32'h110);       p = p + 1; // MMIO CORE_DONE_MASK |= (1<<cid)

            if (cid == 0) begin
                // Core 0 waits until CORE_DONE_MASK == 4'b1111 (15)
                ram[p] = rv_addi(5'd7, 5'd0, 15);      p = p + 1; // x7 = 15
                ram[p] = rv_lw(5'd8, 5'd2, 32'h110);   p = p + 1; // loop: x8 = CORE_DONE_MASK
                ram[p] = rv_bne(5'd8, 5'd7, -4);       p = p + 1; // if x8 != 15 goto loop
                // Verify shared atomic counter == 40
                ram[p] = rv_lw(5'd9, 5'd1, 0);         p = p + 1; // x9 = [0x20000]
                ram[p] = rv_sw(5'd9, 5'd2, 32'h11C);   p = p + 1; // CHECKSUM = x9
                ram[p] = rv_addi(5'd10, 5'd0, 40);     p = p + 1; // x10 = 40
                ram[p] = rv_bne(5'd9, 5'd10, 16);      p = p + 1; // if x9 != 40 goto fail
                // Pass: SIG_PASS = 1, SIG_DONE = 1, spin
                ram[p] = rv_addi(5'd11, 5'd0, 1);      p = p + 1;
                ram[p] = rv_sw(5'd11, 5'd2, 32'h104);  p = p + 1;
                ram[p] = rv_sw(5'd11, 5'd2, 32'h100);  p = p + 1;
                ram[p] = rv_jal(5'd0, 0);              p = p + 1;
                // Fail: SIG_FAIL_CODE = 1, SIG_DONE = 1, spin
                ram[p] = rv_addi(5'd11, 5'd0, 1);      p = p + 1;
                ram[p] = rv_sw(5'd11, 5'd2, 32'h108);  p = p + 1;
                ram[p] = rv_sw(5'd11, 5'd2, 32'h100);  p = p + 1;
                ram[p] = rv_jal(5'd0, 0);              p = p + 1;
            end else begin
                ram[p] = rv_jal(5'd0, 0);              p = p + 1; // spin
            end
        end

        rst_n = 1'b0;
        repeat (6) @(posedge clk);
        rst_n = 1'b1;

        for (cyc = 0; cyc < 15000 && !sig_done; cyc = cyc + 1)
            @(posedge clk);

        repeat (10) @(posedge clk);

        if (!sig_done) begin
            $display("[FAIL] TIMEOUT after %0d cycles | done_mask=0x%x halted=%b fault=%b proto_fault=%b",
                     cyc, sig_core_done_mask, core_halted, core_fault, protocol_fault);
            errs = errs + 1;
        end
        if (sig_pass !== 32'd1) begin
            $display("[FAIL] sig_pass=%0d fail_code=%0d checksum=%0d (expected 40)",
                     sig_pass, sig_fail_code, sig_checksum);
            errs = errs + 1;
        end
        if (protocol_fault || (|core_fault) || (|core_halted)) begin
            $display("[FAIL] fault detected: proto=%b core_fault=%b core_halted=%b",
                     protocol_fault, core_fault, core_halted);
            errs = errs + 1;
        end
        if (sig_checksum !== 32'd40) begin
            $display("[FAIL] atomic counter checksum=%0d expected 40", sig_checksum);
            errs = errs + 1;
        end

        $display("================================================================");
        $display("4-CORE RV32IA ACE SOC TB: CYCLES=%0d | CHECKSUM=%0d | MASK=0x%0x | SNOOPS=%0d | ERRORS=%0d",
                 cyc, sig_checksum, sig_core_done_mask, snoop_cnt, errs);
        $display("================================================================");
        $finish;
    end

endmodule
