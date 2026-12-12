`timescale 1ns/1ps
`include "waycache_defs.vh"

// 写缺失处置口径双档互斥验证激励
// 同一份写缺失样本在两种编译口径下必须呈现互斥相反的结论：
//   WC_WRITE_ALLOCATE=1 写缺失装行：片上新增有效行，后续同址读直接命中，装行计数+1
//   WC_WRITE_ALLOCATE=0 写穿不装：仅直捅慢存，片上不新增有效行，后续同址读仍缺失回填，旁路计数+1
// 四档样本：同组邻路已脏 / 同组邻路干净 / 行内末尾字偏移 / 常规写命中对照（对照档全程绿灯）
module tb_wmiss_policy;
    reg clk;
    reg rst_n;

    reg                  req_valid;
    wire                 req_ready;
    reg  [1:0]           req_op;
    reg  [`WC_ADDR_W-1:0] req_addr;
    reg  [`WC_DATA_W-1:0] req_wdata;
    reg  [`WC_STRB_W-1:0] req_wstrb;
    wire                 rsp_valid;
    wire [`WC_DATA_W-1:0] rsp_rdata;
    wire                 rsp_hit;
    wire                 rsp_err;

    wire                 mem_req_valid;
    wire                 mem_req_write;
    wire [`WC_ADDR_W-1:0] mem_req_addr;
    wire [`WC_DATA_W-1:0] mem_req_wdata;
    reg                  mem_req_ready;
    reg                  mem_rsp_valid;
    reg  [`WC_DATA_W-1:0] mem_rsp_rdata;
    reg                  mem_rsp_err;

    wire [15:0] cnt_req, cnt_rd_hit, cnt_wr_hit, cnt_miss, cnt_wb;
    wire [15:0] cnt_wmiss_fill, cnt_wmiss_bypass;
    wire        dbg_line_alloc_pulse, dbg_bypass_wr_pulse;
    reg  [31:0] slow_mem   [0:1023];
    reg  [31:0] golden_mem [0:1023];

    // 当前口径下的期望：1=写缺失装行，0=写穿不装
    localparam POLICY_ALLOC = (`WC_WRITE_ALLOCATE == 1);
    localparam MODE_ID      = POLICY_ALLOC ? 1 : 0;

    reg        mem_busy;
    reg        mem_is_wr;
    reg [13:0] mem_lat_addr;
    reg [31:0] mem_lat_wdata;
    integer    errors;
    integer    i;
    integer    fill_seen;   // 观测到的装行钩脉冲数
    integer    bypass_seen; // 观测到的旁路直写钩脉冲数
    integer    mem_wr_beats;

    waycache_top dut (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .req_valid             (req_valid),
        .req_ready             (req_ready),
        .req_op                (req_op),
        .req_addr              (req_addr),
        .req_wdata             (req_wdata),
        .req_wstrb             (req_wstrb),
        .rsp_valid             (rsp_valid),
        .rsp_rdata             (rsp_rdata),
        .rsp_hit               (rsp_hit),
        .rsp_err               (rsp_err),
        .mem_req_valid         (mem_req_valid),
        .mem_req_write         (mem_req_write),
        .mem_req_addr          (mem_req_addr),
        .mem_req_wdata         (mem_req_wdata),
        .mem_req_ready         (mem_req_ready),
        .mem_rsp_valid         (mem_rsp_valid),
        .mem_rsp_rdata         (mem_rsp_rdata),
        .mem_rsp_err           (mem_rsp_err),
        .err_clear             (1'b0),
        .watchdog_limit        (16'd64),
        .err_sticky            (),
        .err_timeout           (),
        .err_count             (),
        .cnt_req               (cnt_req),
        .cnt_rd_hit            (cnt_rd_hit),
        .cnt_wr_hit            (cnt_wr_hit),
        .cnt_miss              (cnt_miss),
        .cnt_wb                (cnt_wb),
        .cnt_maint             (),
        .cnt_way_conflict      (),
        .cnt_wmiss_fill        (cnt_wmiss_fill),
        .cnt_wmiss_bypass      (cnt_wmiss_bypass),
        .dbg_state             (),
        .dbg_victim_way        (),
        .dbg_hit_way           (),
        .dbg_byte_parity       (),
        .dbg_line_alloc_pulse  (dbg_line_alloc_pulse),
        .dbg_bypass_wr_pulse   (dbg_bypass_wr_pulse)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 一拍响应慢存模型
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_req_ready <= 1'b1;
            mem_rsp_valid <= 1'b0;
            mem_rsp_rdata <= 32'd0;
            mem_rsp_err   <= 1'b0;
            mem_busy      <= 1'b0;
            mem_is_wr     <= 1'b0;
            mem_lat_addr  <= 14'd0;
            mem_lat_wdata <= 32'd0;
        end else begin
            mem_rsp_valid <= 1'b0;
            mem_rsp_err   <= 1'b0;
            if (!mem_busy) begin
                mem_req_ready <= 1'b1;
                if (mem_req_valid && mem_req_ready) begin
                    mem_busy      <= 1'b1;
                    mem_req_ready <= 1'b0;
                    mem_is_wr     <= mem_req_write;
                    mem_lat_addr  <= mem_req_addr;
                    mem_lat_wdata <= mem_req_wdata;
                end
            end else begin
                mem_busy      <= 1'b0;
                mem_req_ready <= 1'b1;
                mem_rsp_valid <= 1'b1;
                if (mem_is_wr) begin
                    slow_mem[mem_lat_addr[9:0]] <= mem_lat_wdata;
                    mem_rsp_rdata <= 32'd0;
                end else begin
                    mem_rsp_rdata <= slow_mem[mem_lat_addr[9:0]];
                end
            end
        end
    end

    // 装行/旁路钩脉冲旁听（钩必须真实连线，直通或漏接都会被计数戳穿）
    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_line_alloc_pulse) fill_seen   <= fill_seen + 1;
            if (dbg_bypass_wr_pulse)  bypass_seen <= bypass_seen + 1;
            if (mem_req_valid && mem_req_ready && mem_req_write)
                mem_wr_beats <= mem_wr_beats + 1;
        end
    end

    task automatic do_read(input [13:0] addr, input exp_hit);
        reg [31:0] exp_val;
        begin
            exp_val = golden_mem[addr[9:0]];
            @(negedge clk);
            while (!req_ready) @(negedge clk);
            req_valid = 1'b1;
            req_op    = `WC_OP_READ;
            req_addr  = addr;
            req_wdata = 32'd0;
            req_wstrb = 4'b0000;
            @(negedge clk);
            req_valid = 1'b0;
            while (!rsp_valid) @(posedge clk);
            // 黄金主存对读钩：任何口径下读回数据字都必须等于黄金主存真值
            if (rsp_err || rsp_rdata !== exp_val || rsp_hit !== exp_hit) begin
                $display("FAIL_READ addr=0x%04x got=0x%08x exp=0x%08x hit=%0d exp_hit=%0d err=%0d",
                         addr, rsp_rdata, exp_val, rsp_hit, exp_hit, rsp_err);
                errors = errors + 1;
            end
        end
    endtask

    task automatic do_write(input [13:0] addr, input [31:0] wdata, input [3:0] strb, input exp_hit);
        reg [31:0] cur;
        begin
            cur = golden_mem[addr[9:0]];
            if (strb[0]) cur[7:0]   = wdata[7:0];
            if (strb[1]) cur[15:8]  = wdata[15:8];
            if (strb[2]) cur[23:16] = wdata[23:16];
            if (strb[3]) cur[31:24] = wdata[31:24];
            golden_mem[addr[9:0]] = cur;

            @(negedge clk);
            while (!req_ready) @(negedge clk);
            req_valid = 1'b1;
            req_op    = `WC_OP_WRITE;
            req_addr  = addr;
            req_wdata = wdata;
            req_wstrb = strb;
            @(negedge clk);
            req_valid = 1'b0;
            while (!rsp_valid) @(posedge clk);
            if (rsp_err || rsp_hit !== exp_hit) begin
                $display("FAIL_WRITE addr=0x%04x hit=%0d exp_hit=%0d err=%0d",
                         addr, rsp_hit, exp_hit, rsp_err);
                errors = errors + 1;
            end
        end
    endtask

    task automatic do_flush;
        begin
            @(negedge clk);
            while (!req_ready) @(negedge clk);
            req_valid = 1'b1;
            req_op    = `WC_OP_FLUSH_ALL;
            req_addr  = 14'd0;
            req_wdata = 32'd0;
            req_wstrb = 4'b0000;
            @(negedge clk);
            req_valid = 1'b0;
            while (!rsp_valid) @(posedge clk);
        end
    endtask

    // 单档写缺失样本：返回后续同址读的实际命中结论，由调用方按口径核对
    // label: 1=同组邻路已脏 2=同组邻路干净 3=行内末尾字偏移
    task automatic run_wmiss_sample(
        input integer label,
        input [13:0]  neigh_addr,
        input         neigh_dirty,
        input [13:0]  miss_addr,
        input [1:0]   miss_off,
        input [31:0]  miss_wdata
    );
        integer fill_before;
        integer bypass_before;
        integer wb_before;
        integer wr_beats_before;
        reg     got_read_hit;
        begin
            // 先在同组邻路造一条已脏（写装入）或干净（读装入）的缓存行
            if (neigh_dirty) begin
                do_write(neigh_addr, 32'hD170_0000 ^ neigh_addr, 4'b1111, 1'b0);
            end else begin
                do_read(neigh_addr, 1'b0);
            end

            fill_before   = fill_seen;
            bypass_before = bypass_seen;
            wb_before     = cnt_wb;
            wr_beats_before = mem_wr_beats;

            // 落到双路均未命中地址的写请求
            do_write(miss_addr, miss_wdata, 4'b1111, 1'b0);

            // 慢存必须已完成该字写入：写穿不装口径下当拍即落慢存；
            // 装行口径下脏字先留片上，终局冲刷后由下方黄金主存全量对读兜底
            if (!POLICY_ALLOC && slow_mem[miss_addr[9:0]] !== miss_wdata) begin
                $display("FAIL_SLOW_WR label=%0d addr=0x%04x slow=0x%08x exp=0x%08x",
                         label, miss_addr, slow_mem[miss_addr[9:0]], miss_wdata);
                errors = errors + 1;
            end

            // 紧随其后的同地址读
            do_read(miss_addr, POLICY_ALLOC ? 1'b1 : 1'b0);
            got_read_hit = rsp_hit;

            // 装行口径三方锁定：装行钩、装行计数、后续读命中必须同时成立
            if (POLICY_ALLOC) begin
                if (fill_seen <= fill_before) begin
                    $display("FAIL_FILL_HOOK %0d 装行钩未观测到脉冲", label);
                    errors = errors + 1;
                end
                if (cnt_wmiss_fill <= fill_before) begin
                    $display("FAIL_FILL_CNT %0d cnt_wmiss_fill 未增长", label);
                    errors = errors + 1;
                end
                if (bypass_seen != bypass_before || cnt_wmiss_bypass != bypass_before) begin
                    $display("FAIL_FILL_MUTEX %0d 装行口径下出现旁路直写动作", label);
                    errors = errors + 1;
                end
                if (!got_read_hit) begin
                    $display("FAIL_FILL_HIT %0d 装行口径后续同址读未命中", label);
                    errors = errors + 1;
                end
            end else begin
                // 写穿不装：片上不得新增有效行，后续读必须仍走缺失回填
                if (fill_seen != fill_before || cnt_wmiss_fill != fill_before) begin
                    $display("FAIL_BYPASS_MUTEX %0d 不装口径下虚报装行", label);
                    errors = errors + 1;
                end
                if (bypass_seen <= bypass_before) begin
                    $display("FAIL_BYPASS_HOOK %0d 旁路直写钩未观测到脉冲", label);
                    errors = errors + 1;
                end
                if (cnt_wmiss_bypass <= bypass_before) begin
                    $display("FAIL_BYPASS_CNT %0d cnt_wmiss_bypass 未增长", label);
                    errors = errors + 1;
                end
                if (got_read_hit) begin
                    $display("FAIL_BYPASS_MISS %0d 不装口径后续同址读虚命中", label);
                    errors = errors + 1;
                end
                // 写穿不装不得触发替换写回，也不得做整行回填（慢存写拍仅该单字）
                if (cnt_wb != wb_before) begin
                    $display("FAIL_BYPASS_WB %0d 不装口径误触发替换写回 cnt_wb=%0d", label, cnt_wb);
                    errors = errors + 1;
                end
                if (mem_wr_beats != wr_beats_before + 1) begin
                    $display("FAIL_BYPASS_BEATS %0d 慢存写拍=%0d 期望仅1拍单字直写",
                             label, mem_wr_beats - wr_beats_before);
                    errors = errors + 1;
                end
            end

            $display("WMISS_CASE label=%0d miss_addr=0x%04x set=%0d off=%0d neigh_dirty=%0d policy_alloc=%0d fill=%0d bypass=%0d read_hit=%0d wb=%0d",
                     label, miss_addr, miss_addr[5:2], miss_off, neigh_dirty,
                     POLICY_ALLOC, cnt_wmiss_fill, cnt_wmiss_bypass, got_read_hit, cnt_wb);
        end
    endtask

    initial begin
        errors       = 0;
        fill_seen    = 0;
        bypass_seen  = 0;
        mem_wr_beats = 0;
        req_valid = 1'b0;
        req_op    = 2'b00;
        req_addr  = 14'd0;
        req_wdata = 32'd0;
        req_wstrb = 4'b0000;
        for (i = 0; i < 1024; i = i + 1) begin
            slow_mem[i]   = 32'h5A00_0000 | i;
            golden_mem[i] = 32'h5A00_0000 | i;
        end

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        $display("WMISS_POLICY mode_id=%0d", MODE_ID);

        // 档位一：同组邻路已脏（组 5：邻路 0x0014，目标 0x0054 同组不同标记）
        run_wmiss_sample(1, 14'h0014, 1'b1, 14'h0054, 2'd0, 32'hFADE_1001);

        // 档位二：同组邻路干净（组 6：邻路 0x0018 冷读装入，目标 0x0058）
        run_wmiss_sample(2, 14'h0018, 1'b0, 14'h0058, 2'd0, 32'hFADE_2002);

        // 档位三：写落在行内末尾字偏移 off=3（组 7：目标 0x005F）
        run_wmiss_sample(3, 14'h001C, 1'b1, 14'h005F, 2'd3, 32'hFADE_3003);

        // 档位四：常规写命中对照（先冷读装行，再写命中），两种口径下都必须命中且绿灯
        do_read(14'h0020, 1'b0);                       // 组 8 冷读缺失装行
        do_write(14'h0023, 32'hBEEF_4004, 4'b1111, 1'b1); // 同行 off=3 写命中
        do_read(14'h0023, 1'b1);                       // 立即读命中
        if (rsp_rdata !== 32'hBEEF_4004) begin
            $display("FAIL_HIT_CONTROL rdata=0x%08x", rsp_rdata);
            errors = errors + 1;
        end
        $display("WMISS_CASE label=write_hit_control addr=0x%04x policy_alloc=%0d wr_hit=%0d fill=%0d bypass=%0d",
                 14'h0023, POLICY_ALLOC, cnt_wr_hit, cnt_wmiss_fill, cnt_wmiss_bypass);

        // 终局冲刷后逐字黄金主存对读（写回/直写两条路径都必须与真值一致）
        do_flush();
        for (i = 0; i < 256; i = i + 1) begin
            if (slow_mem[i] !== golden_mem[i]) begin
                $display("FAIL_MEM addr=0x%04x slow=0x%08x gold=0x%08x", i, slow_mem[i], golden_mem[i]);
                errors = errors + 1;
            end
        end

        // 互斥口径总检：两钩计数在同一口径下一升一零，绝不允许同时动作
        if (POLICY_ALLOC) begin
            if (cnt_wmiss_fill == 16'd0 || cnt_wmiss_bypass != 16'd0 || fill_seen == 0 || bypass_seen != 0) begin
                $display("FAIL_POLICY_MUTEX_ALLOC fill=%0d bypass=%0d fill_pulse=%0d bypass_pulse=%0d",
                         cnt_wmiss_fill, cnt_wmiss_bypass, fill_seen, bypass_seen);
                errors = errors + 1;
            end
        end else begin
            if (cnt_wmiss_bypass == 16'd0 || cnt_wmiss_fill != 16'd0 || bypass_seen == 0 || fill_seen != 0) begin
                $display("FAIL_POLICY_MUTEX_BYPASS fill=%0d bypass=%0d fill_pulse=%0d bypass_pulse=%0d",
                         cnt_wmiss_fill, cnt_wmiss_bypass, fill_seen, bypass_seen);
                errors = errors + 1;
            end
        end

        $display("SUMMARY mode_id=%0d req=%0d rd_hit=%0d wr_hit=%0d miss=%0d wb=%0d fill=%0d bypass=%0d fill_pulse=%0d bypass_pulse=%0d errors=%0d",
                 MODE_ID,
                 cnt_req, cnt_rd_hit, cnt_wr_hit, cnt_miss, cnt_wb,
                 cnt_wmiss_fill, cnt_wmiss_bypass, fill_seen, bypass_seen, errors);

        if (errors == 0) begin
            $display("SIM_PASS wmiss_policy_mode%0d", MODE_ID);
        end else begin
            $display("SIM_FAIL wmiss_policy errors=%0d", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule
