`ifndef WAYCACHE_DEFS_VH
`define WAYCACHE_DEFS_VH

`define WC_ADDR_W      14
`define WC_DATA_W      32
`define WC_STRB_W      4
`define WC_OFF_W       2
`define WC_IDX_W       4
`define WC_TAG_W       8
`define WC_NUM_SETS    16
`define WC_NUM_WAYS    2
`define WC_LINE_WORDS  4
`define WC_TOTAL_WORDS 128

// 写缺失处置口径编译开关：
//   1（默认）= 写缺失装行（write-allocate）：缺失先整行回填、合并写入并置脏，后续同址读命中
//   0        = 写穿不装（no-write-allocate）：写缺失只把该字直捅下级慢存，片上不新增有效行，后续同址读仍缺失回填
// 可在编译命令行以 -DWC_WRITE_ALLOCATE=0 切换到对面口径
`ifndef WC_WRITE_ALLOCATE
`define WC_WRITE_ALLOCATE 1
`endif

// 处理器请求操作编码
`define WC_OP_READ      2'b00
`define WC_OP_WRITE     2'b01
`define WC_OP_INV_ADDR  2'b10
`define WC_OP_FLUSH_ALL 2'b11

// 主控制器状态编码
`define WC_ST_IDLE        4'd0
`define WC_ST_LOOKUP      4'd1
`define WC_ST_WB_LOAD     4'd2
`define WC_ST_WB_REQ      4'd3
`define WC_ST_WB_WAIT     4'd4
`define WC_ST_REFILL_REQ  4'd5
`define WC_ST_REFILL_WAIT 4'd6
`define WC_ST_REFILL_DONE 4'd7
`define WC_ST_MAINT_INV   4'd8
`define WC_ST_FLUSH_SCAN  4'd9
`define WC_ST_FLUSH_NEXT  4'd10
`define WC_ST_ERR_RSP     4'd11
`define WC_ST_BYPASS_REQ  4'd12
`define WC_ST_BYPASS_WAIT 4'd13

// 下级慢存握手超时默认拍数上限
`define WC_WATCHDOG_LIMIT 16'd64

`endif
