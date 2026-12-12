`include "waycache_defs.vh"

// 硬件性能与事件计数器：统计读写命中、缺失、脏行写回、维护操作与双路异常
// 另设写缺失装行/旁路直写一对互斥计数，用于写缺失处置口径的三方联检
module perf_counters (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        inc_req,
    input  wire        inc_rd_hit,
    input  wire        inc_wr_hit,
    input  wire        inc_miss,
    input  wire        inc_wb,
    input  wire        inc_maint,
    input  wire        inc_way_conflict,
    input  wire        inc_wmiss_fill,
    input  wire        inc_wmiss_bypass,

    output reg  [15:0] cnt_req,
    output reg  [15:0] cnt_rd_hit,
    output reg  [15:0] cnt_wr_hit,
    output reg  [15:0] cnt_miss,
    output reg  [15:0] cnt_wb,
    output reg  [15:0] cnt_maint,
    output reg  [15:0] cnt_way_conflict,
    output reg  [15:0] cnt_wmiss_fill,
    output reg  [15:0] cnt_wmiss_bypass
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt_req           <= 16'd0;
            cnt_rd_hit        <= 16'd0;
            cnt_wr_hit        <= 16'd0;
            cnt_miss          <= 16'd0;
            cnt_wb            <= 16'd0;
            cnt_maint         <= 16'd0;
            cnt_way_conflict  <= 16'd0;
            cnt_wmiss_fill    <= 16'd0;
            cnt_wmiss_bypass  <= 16'd0;
        end else begin
            if (inc_req)          cnt_req          <= cnt_req + 16'd1;
            if (inc_rd_hit)       cnt_rd_hit       <= cnt_rd_hit + 16'd1;
            if (inc_wr_hit)       cnt_wr_hit       <= cnt_wr_hit + 16'd1;
            if (inc_miss)         cnt_miss         <= cnt_miss + 16'd1;
            if (inc_wb)           cnt_wb           <= cnt_wb + 16'd1;
            if (inc_maint)        cnt_maint        <= cnt_maint + 16'd1;
            if (inc_way_conflict) cnt_way_conflict <= cnt_way_conflict + 16'd1;
            if (inc_wmiss_fill)   cnt_wmiss_fill   <= cnt_wmiss_fill + 16'd1;
            if (inc_wmiss_bypass) cnt_wmiss_bypass <= cnt_wmiss_bypass + 16'd1;
        end
    end
endmodule
