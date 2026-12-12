#!/bin/sh
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"
RTL="rtl/addr_decoder.v rtl/tag_array.v rtl/data_array.v rtl/repl_lru.v rtl/hit_arbiter.v rtl/wb_buffer.v rtl/refill_fsm.v rtl/maint_engine.v rtl/perf_counters.v rtl/bus_watchdog.v rtl/line_checksum.v rtl/waycache_top.v rtl/dual_bank_guard.v"

# 默认写缺失装行口径下的双通道隔墙
iverilog -g2005 -I rtl -DWC_WRITE_ALLOCATE=1 -o "$OUT/dual_alloc.vvp" $RTL tb/tb_dual_isolation.v
vvp "$OUT/dual_alloc.vvp" 2>&1 | tee "$OUT/dual.log"
grep -q "SIM_PASS dual_isolation" "$OUT/dual.log"

# 写穿不装口径下重验隔墙：旁路装行计数必须保持通道私有
iverilog -g2005 -I rtl -DWC_WRITE_ALLOCATE=0 -o "$OUT/dual_bypass.vvp" $RTL tb/tb_dual_isolation.v
vvp "$OUT/dual_bypass.vvp" 2>&1 | tee -a "$OUT/dual.log"
grep -q "SIM_PASS dual_isolation" "$OUT/dual.log"

echo "DUAL_PASS both_policies_isolated"
