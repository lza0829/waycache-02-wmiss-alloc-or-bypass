#!/bin/sh
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"
RTL="rtl/addr_decoder.v rtl/tag_array.v rtl/data_array.v rtl/repl_lru.v rtl/hit_arbiter.v rtl/wb_buffer.v rtl/refill_fsm.v rtl/maint_engine.v rtl/perf_counters.v rtl/bus_watchdog.v rtl/line_checksum.v rtl/waycache_top.v"

# 档位甲：写缺失装行（默认口径），装行钩必须动作、后续同址读必须命中
iverilog -g2005 -I rtl -DWC_WRITE_ALLOCATE=1 -o "$OUT/wmiss_alloc.vvp" $RTL tb/tb_wmiss_policy.v
vvp "$OUT/wmiss_alloc.vvp" 2>&1 | tee "$OUT/wmiss_alloc.log"
grep -q "SIM_PASS wmiss_policy_mode1" "$OUT/wmiss_alloc.log"

# 档位乙：写穿不装（对面口径），旁路钩必须动作、片上不新增有效行、后续同址读仍缺失
iverilog -g2005 -I rtl -DWC_WRITE_ALLOCATE=0 -o "$OUT/wmiss_bypass.vvp" $RTL tb/tb_wmiss_policy.v
vvp "$OUT/wmiss_bypass.vvp" 2>&1 | tee "$OUT/wmiss_bypass.log"
grep -q "SIM_PASS wmiss_policy_mode0" "$OUT/wmiss_bypass.log"

echo "WMISS_PASS both_policies_mutex_verified"
