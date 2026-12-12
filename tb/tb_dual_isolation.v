`timescale 1ns/1ps
`include "waycache_defs.vh"

// 双通道隔离并跑验证激励：通道甲与通道乙访问同组号不同数据时互不污染
module tb_dual_isolation;
    reg clk;
    reg rst_n;

    reg a_req_valid, b_req_valid;
    wire a_req_ready, b_req_ready;
    reg [1:0] a_req_op, b_req_op;
    reg [13:0] a_req_addr, b_req_addr;
    reg [31:0] a_req_wdata, b_req_wdata;
    reg [3:0]  a_req_wstrb, b_req_wstrb;
    wire a_rsp_valid, b_rsp_valid;
    wire [31:0] a_rsp_rdata, b_rsp_rdata;
    wire a_rsp_hit, b_rsp_hit, a_rsp_err, b_rsp_err;

    wire a_mem_req_valid, a_mem_req_write, b_mem_req_valid, b_mem_req_write;
    wire [13:0] a_mem_req_addr, b_mem_req_addr;
    wire [31:0] a_mem_req_wdata, b_mem_req_wdata;
    reg a_mem_req_ready, a_mem_rsp_valid, b_mem_req_ready, b_mem_rsp_valid;
    reg [31:0] a_mem_rsp_rdata, b_mem_rsp_rdata;
    wire [15:0] a_cnt_miss, a_cnt_wb, b_cnt_miss, b_cnt_wb;
    wire [15:0] a_cnt_fill, a_cnt_bypass, b_cnt_fill, b_cnt_bypass;
    wire        a_alloc_pulse, a_bypass_pulse, b_alloc_pulse, b_bypass_pulse;

    // 当前编译口径：1=写缺失装行，0=写穿不装
    localparam POLICY_ALLOC = (`WC_WRITE_ALLOCATE == 1);

    reg [31:0] mem_a [0:1023];
    reg [31:0] mem_b [0:1023];
    integer i;
    integer errors;
    integer a_fill_pulses, a_bypass_pulses, b_fill_pulses, b_bypass_pulses;

    // 旁路装行计数钩旁听：脉冲必须只归属本通道，跨通道串改即判负
    always @(posedge clk) begin
        if (rst_n) begin
            if (a_alloc_pulse)  a_fill_pulses   <= a_fill_pulses + 1;
            if (a_bypass_pulse) a_bypass_pulses <= a_bypass_pulses + 1;
            if (b_alloc_pulse)  b_fill_pulses   <= b_fill_pulses + 1;
            if (b_bypass_pulse) b_bypass_pulses <= b_bypass_pulses + 1;
        end
    end

    dual_bank_guard dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .a_req_valid     (a_req_valid),
        .a_req_ready     (a_req_ready),
        .a_req_op        (a_req_op),
        .a_req_addr      (a_req_addr),
        .a_req_wdata     (a_req_wdata),
        .a_req_wstrb     (a_req_wstrb),
        .a_rsp_valid     (a_rsp_valid),
        .a_rsp_rdata     (a_rsp_rdata),
        .a_rsp_hit       (a_rsp_hit),
        .a_rsp_err       (a_rsp_err),
        .a_mem_req_valid (a_mem_req_valid),
        .a_mem_req_write (a_mem_req_write),
        .a_mem_req_addr  (a_mem_req_addr),
        .a_mem_req_wdata (a_mem_req_wdata),
        .a_mem_req_ready (a_mem_req_ready),
        .a_mem_rsp_valid (a_mem_rsp_valid),
        .a_mem_rsp_rdata (a_mem_rsp_rdata),
        .a_mem_rsp_err   (1'b0),
        .a_cnt_miss      (a_cnt_miss),
        .a_cnt_wb        (a_cnt_wb),
        .a_cnt_wmiss_fill   (a_cnt_fill),
        .a_cnt_wmiss_bypass (a_cnt_bypass),
        .a_line_alloc_pulse (a_alloc_pulse),
        .a_bypass_wr_pulse  (a_bypass_pulse),
        .b_req_valid     (b_req_valid),
        .b_req_ready     (b_req_ready),
        .b_req_op        (b_req_op),
        .b_req_addr      (b_req_addr),
        .b_req_wdata     (b_req_wdata),
        .b_req_wstrb     (b_req_wstrb),
        .b_rsp_valid     (b_rsp_valid),
        .b_rsp_rdata     (b_rsp_rdata),
        .b_rsp_hit       (b_rsp_hit),
        .b_rsp_err       (b_rsp_err),
        .b_mem_req_valid (b_mem_req_valid),
        .b_mem_req_write (b_mem_req_write),
        .b_mem_req_addr  (b_mem_req_addr),
        .b_mem_req_wdata (b_mem_req_wdata),
        .b_mem_req_ready (b_mem_req_ready),
        .b_mem_rsp_valid (b_mem_rsp_valid),
        .b_mem_rsp_rdata (b_mem_rsp_rdata),
        .b_mem_rsp_err   (1'b0),
        .b_cnt_miss      (b_cnt_miss),
        .b_cnt_wb        (b_cnt_wb),
        .b_cnt_wmiss_fill   (b_cnt_fill),
        .b_cnt_wmiss_bypass (b_cnt_bypass),
        .b_line_alloc_pulse (b_alloc_pulse),
        .b_bypass_wr_pulse  (b_bypass_pulse)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 独立 1 拍响应慢存甲与乙
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_mem_req_ready <= 1'b1;
            a_mem_rsp_valid <= 1'b0;
            a_mem_rsp_rdata <= 32'd0;
            b_mem_req_ready <= 1'b1;
            b_mem_rsp_valid <= 1'b0;
            b_mem_rsp_rdata <= 32'd0;
        end else begin
            a_mem_rsp_valid <= 1'b0;
            if (a_mem_req_valid && a_mem_req_ready) begin
                a_mem_rsp_valid <= 1'b1;
                if (a_mem_req_write) mem_a[a_mem_req_addr[9:0]] <= a_mem_req_wdata;
                else a_mem_rsp_rdata <= mem_a[a_mem_req_addr[9:0]];
            end
            b_mem_rsp_valid <= 1'b0;
            if (b_mem_req_valid && b_mem_req_ready) begin
                b_mem_rsp_valid <= 1'b1;
                if (b_mem_req_write) mem_b[b_mem_req_addr[9:0]] <= b_mem_req_wdata;
                else b_mem_rsp_rdata <= mem_b[b_mem_req_addr[9:0]];
            end
        end
    end

    task automatic run_a(input [1:0] op, input [13:0] addr, input [31:0] wdata);
        begin
            @(negedge clk); while (!a_req_ready) @(negedge clk);
            a_req_valid = 1'b1; a_req_op = op; a_req_addr = addr; a_req_wdata = wdata; a_req_wstrb = 4'b1111;
            @(negedge clk); a_req_valid = 1'b0;
            while (!a_rsp_valid) @(posedge clk);
            $display("BANK_A op=%0d addr=0x%04x hit=%0d rdata=0x%08x", op, addr, a_rsp_hit, a_rsp_rdata);
        end
    endtask

    task automatic run_b(input [1:0] op, input [13:0] addr, input [31:0] wdata);
        begin
            @(negedge clk); while (!b_req_ready) @(negedge clk);
            b_req_valid = 1'b1; b_req_op = op; b_req_addr = addr; b_req_wdata = wdata; b_req_wstrb = 4'b1111;
            @(negedge clk); b_req_valid = 1'b0;
            while (!b_rsp_valid) @(posedge clk);
            $display("BANK_B op=%0d addr=0x%04x hit=%0d rdata=0x%08x", op, addr, b_rsp_hit, b_rsp_rdata);
        end
    endtask

    task automatic read_a(input [13:0] addr);
        begin
            @(negedge clk); while (!a_req_ready) @(negedge clk);
            a_req_valid = 1'b1; a_req_op = `WC_OP_READ; a_req_addr = addr;
            a_req_wdata = 32'd0; a_req_wstrb = 4'b0000;
            @(negedge clk); a_req_valid = 1'b0;
            while (!a_rsp_valid) @(posedge clk);
            $display("BANK_A_READ addr=0x%04x hit=%0d rdata=0x%08x", addr, a_rsp_hit, a_rsp_rdata);
        end
    endtask

    task automatic read_b(input [13:0] addr);
        begin
            @(negedge clk); while (!b_req_ready) @(negedge clk);
            b_req_valid = 1'b1; b_req_op = `WC_OP_READ; b_req_addr = addr;
            b_req_wdata = 32'd0; b_req_wstrb = 4'b0000;
            @(negedge clk); b_req_valid = 1'b0;
            while (!b_rsp_valid) @(posedge clk);
            $display("BANK_B_READ addr=0x%04x hit=%0d rdata=0x%08x", addr, b_rsp_hit, b_rsp_rdata);
        end
    endtask

    initial begin
        errors = 0;
        a_fill_pulses = 0; a_bypass_pulses = 0;
        b_fill_pulses = 0; b_bypass_pulses = 0;
        a_req_valid = 1'b0; b_req_valid = 1'b0;
        a_req_op = 2'd0; b_req_op = 2'd0;
        a_req_addr = 14'd0; b_req_addr = 14'd0;
        a_req_wdata = 32'd0; b_req_wdata = 32'd0;
        a_req_wstrb = 4'b1111; b_req_wstrb = 4'b1111;
        for (i = 0; i < 1024; i = i + 1) begin
            mem_a[i] = 32'hAA00_0000 | i;
            mem_b[i] = 32'hBB00_0000 | i;
        end

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 甲乙同时访问相同字地址 0x0010（组 4），写入截然不同的数据
        run_a(`WC_OP_WRITE, 14'h0010, 32'hA1A1_0010);
        run_b(`WC_OP_WRITE, 14'h0010, 32'hB2B2_0010);

        // 甲触发组 4 三路冲突替换写回，不应影响乙的命中与数据
        run_a(`WC_OP_WRITE, 14'h0050, 32'hA1A1_0050);
        run_a(`WC_OP_WRITE, 14'h0090, 32'hA1A1_0090);

        run_b(`WC_OP_READ,  14'h0010, 32'd0);
        // 装行口径下乙直接命中；写穿口径下乙虽缺失回填，但数据仍必须是乙自己写入的值
        if (b_rsp_rdata !== 32'hB2B2_0010 || b_cnt_wb !== 16'd0) errors = errors + 1;
        if (POLICY_ALLOC && !b_rsp_hit) errors = errors + 1;
        if (!POLICY_ALLOC && b_rsp_hit) errors = errors + 1;

        run_a(`WC_OP_READ,  14'h0010, 32'd0);
        if (a_rsp_rdata !== 32'hA1A1_0010) errors = errors + 1;
        // 装行口径下甲经历过脏路替换写回；写穿口径下片上从不置脏，写回必须为零
        if (POLICY_ALLOC && a_cnt_wb < 16'd1) errors = errors + 1;
        if (!POLICY_ALLOC && a_cnt_wb !== 16'd0) errors = errors + 1;

        // —— 写缺失装行/旁路计数的隔墙私有对拍 ——
        // 先快照通道甲的全部私有计数与脉冲旁听值（甲在本段不发起任何请求）
        begin : snap_block
            integer a_fill_snap, a_bypass_snap, a_miss_snap, a_wb_snap;
            integer a_fill_pulse_snap, a_bypass_pulse_snap;
            a_fill_snap        = a_cnt_fill;
            a_bypass_snap      = a_cnt_bypass;
            a_miss_snap        = a_cnt_miss;
            a_wb_snap          = a_cnt_wb;
            a_fill_pulse_snap  = a_fill_pulses;
            a_bypass_pulse_snap = a_bypass_pulses;

            // 通道乙在独立地址（组 12，甲乙此前均未触碰）发生一次写缺失
            run_b(`WC_OP_WRITE, 14'h0030, 32'hB3B3_0030);
            // 紧随其后的同址读：装行口径应命中，不装口径应仍缺失，但数据必须正确
            read_b(14'h0030);
            if (b_rsp_rdata !== 32'hB3B3_0030) begin
                $display("FAIL_DUAL_WMISS_B_RDATA rdata=0x%08x", b_rsp_rdata);
                errors = errors + 1;
            end
            if (POLICY_ALLOC !== b_rsp_hit) begin
                $display("FAIL_DUAL_WMISS_B_HIT policy_alloc=%0d got_hit=%0d", POLICY_ALLOC, b_rsp_hit);
                errors = errors + 1;
            end

            // 邻核未发生写缺失的独立会话不得被串改：甲的计数与脉冲快照必须逐项保持原貌
            if (a_cnt_fill !== a_fill_snap || a_cnt_bypass !== a_bypass_snap
             || a_cnt_miss !== a_miss_snap || a_cnt_wb !== a_wb_snap
             || a_fill_pulses !== a_fill_pulse_snap
             || a_bypass_pulses !== a_bypass_pulse_snap) begin
                $display("FAIL_DUAL_CROSSTALK_A 甲独立会话被乙串改 fill:%0d->%0d bypass:%0d->%0d miss:%0d->%0d wb:%0d->%0d",
                         a_fill_snap, a_cnt_fill, a_bypass_snap, a_cnt_bypass,
                         a_miss_snap, a_cnt_miss, a_wb_snap, a_cnt_wb);
                errors = errors + 1;
            end
        end

        // 通道乙的计数与本通道脉冲旁听值必须一致（钩真实连线，无直通无漏接）
        if (a_cnt_fill !== a_fill_pulses || a_cnt_bypass !== a_bypass_pulses) begin
            $display("FAIL_DUAL_HOOK_MISMATCH_A fill=%0d pulse=%0d bypass=%0d pulse=%0d",
                     a_cnt_fill, a_fill_pulses, a_cnt_bypass, a_bypass_pulses);
            errors = errors + 1;
        end
        if (b_cnt_fill !== b_fill_pulses || b_cnt_bypass !== b_bypass_pulses) begin
            $display("FAIL_DUAL_HOOK_MISMATCH_B fill=%0d pulse=%0d bypass=%0d pulse=%0d",
                     b_cnt_fill, b_fill_pulses, b_cnt_bypass, b_bypass_pulses);
            errors = errors + 1;
        end
        $display("DUAL_WMISS a_fill=%0d a_bypass=%0d b_fill=%0d b_bypass=%0d b_hit=%0d",
                 a_cnt_fill, a_cnt_bypass, b_cnt_fill, b_cnt_bypass, b_rsp_hit);

        $display("SUMMARY a_miss=%0d a_wb=%0d b_miss=%0d b_wb=%0d a_fill=%0d a_bypass=%0d b_fill=%0d b_bypass=%0d errors=%0d",
                 a_cnt_miss, a_cnt_wb, b_cnt_miss, b_cnt_wb,
                 a_cnt_fill, a_cnt_bypass, b_cnt_fill, b_cnt_bypass, errors);
        if (errors == 0) begin
            $display("SIM_PASS dual_isolation");
        end else begin
            $display("SIM_FAIL dual_isolation errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule
