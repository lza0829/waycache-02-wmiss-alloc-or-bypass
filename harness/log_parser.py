"""仿真事件日志解析：将仿真输出转换为结构化中文表格与波形轨道。"""

from __future__ import annotations

import re

_KV_RE = re.compile(r"([a-zA-Z0-9_]+)=([^\s]+)")

STATE_LABELS = {
    "0": "空闲待命",
    "1": "双路查表",
    "2": "装入写回行",
    "3": "发写回请求",
    "4": "等写回确认",
    "5": "发回填请求",
    "6": "等回填数据",
    "7": "回填落定",
    "8": "按址清行",
    "9": "全片扫描",
    "10": "扫描步进",
    "11": "异常收口",
}

OP_LABELS = {
    "0": "读取",
    "1": "写入",
    "2": "按址失效",
    "3": "全片冲刷",
    "READ": "读取",
    "WRITE": "写入",
}

# 写缺失四档样本编号到中文档位名
WMISS_CASE_LABELS = {
    "1": "同组邻路已脏",
    "2": "同组邻路干净",
    "3": "行内末尾字偏移",
}


def parse_wmiss_log(log: str) -> dict:
    """解析写缺失双口径仿真日志，返回两档口径的结构化结论与互斥核对结果。"""
    mode_lines = parse_tagged_lines(log, "WMISS_POLICY")
    case_lines = parse_tagged_lines(log, "WMISS_CASE")
    summaries = parse_tagged_lines(log, "SUMMARY")

    modes: dict[str, dict] = {}
    for m in mode_lines:
        mode_id = m.get("mode_id", "")
        mode_key = "alloc" if mode_id == "1" else "bypass"
        modes[mode_key] = {"mode_id": mode_id}

    case_rows: list[list[str]] = []
    for c in case_lines:
        label_raw = c.get("label", "")
        if label_raw in WMISS_CASE_LABELS:
            label = WMISS_CASE_LABELS[label_raw]
        elif label_raw == "write_hit_control":
            label = "常规写命中对照"
        else:
            label = label_raw
        policy_alloc = c.get("policy_alloc", "—")
        mode_text = "写缺失装行" if policy_alloc == "1" else "写穿不装"
        read_hit = "命中" if c.get("read_hit") == "1" else ("缺失" if "read_hit" in c else "—")
        case_rows.append(
            [
                label,
                c.get("miss_addr", c.get("addr", "—")),
                f"第 {c.get('set', '—')} 组" if "set" in c else "对照样本",
                f"字位 {c.get('off', '—')}" if "off" in c else "—",
                mode_text,
                c.get("fill", "0"),
                c.get("bypass", "0"),
                read_hit,
                c.get("wb", "0"),
            ]
        )

    summary_by_mode: dict[str, dict] = {}
    for s in summaries:
        mode_key = "alloc" if s.get("mode_id") == "1" else "bypass"
        summary_by_mode[mode_key] = s

    mutex_ok = True
    for key, s in summary_by_mode.items():
        fill = int(s.get("fill", "0") or "0")
        bypass = int(s.get("bypass", "0") or "0")
        fill_pulse = int(s.get("fill_pulse", "0") or "0")
        bypass_pulse = int(s.get("bypass_pulse", "0") or "0")
        if key == "alloc":
            # 装行档：装行计数/钩脉冲必须为正，旁路必须恒零
            mutex_ok &= fill > 0 and bypass == 0 and fill_pulse > 0 and bypass_pulse == 0
        else:
            # 不装档：旁路计数/钩脉冲必须为正，装行必须恒零
            mutex_ok &= bypass > 0 and fill == 0 and bypass_pulse > 0 and fill_pulse == 0

    return {
        "modes": modes,
        "case_rows": case_rows,
        "summaries": summary_by_mode,
        "mutex_ok": mutex_ok and len(summary_by_mode) == 2,
    }


def parse_tagged_lines(log: str, prefix: str) -> list[dict[str, str]]:
    items: list[dict[str, str]] = []
    token = prefix + " "
    for raw in (log or "").splitlines():
        line = raw.strip()
        if not line.startswith(token):
            continue
        pairs = dict(_KV_RE.findall(line[len(token):]))
        if pairs:
            items.append(pairs)
    return items


def parse_summary(log: str) -> dict[str, str]:
    rows = parse_tagged_lines(log, "SUMMARY")
    return rows[-1] if rows else {}


def parse_wave_tracks(log: str, limit: int = 48) -> tuple[list[dict], list[list[str]]]:
    samples = parse_tagged_lines(log, "WAVE")[:limit]
    if not samples:
        return [], []

    cycles = [int(s.get("cyc", "0")) for s in samples]
    track_specs = [
        ("处理器请求", "req", "#7C1D35"),
        ("控制器应答", "rsp", "#1E6B52"),
        ("双路命中", "hit", "#255C7A"),
        ("慢存总线忙", "mem_v", "#9A5B13"),
        ("脏行写回", "mem_w", "#B83227"),
        ("选中路号", "way", "#4A453F"),
    ]
    tracks = []
    for label, key, color in track_specs:
        tracks.append(
            {
                "label": label,
                "color": color,
                "values": [1 if s.get(key, "0") == "1" else 0 for s in samples],
                "cycles": cycles,
            }
        )

    event_rows: list[list[str]] = []
    prev_state = None
    for s in samples:
        st = s.get("state", "0")
        interesting = (
            st != prev_state
            or s.get("req") == "1"
            or s.get("rsp") == "1"
            or s.get("mem_v") == "1"
        )
        if interesting:
            event_rows.append(
                [
                    f"第 {s.get('cyc', '0')} 拍",
                    STATE_LABELS.get(st, f"状态 {st}"),
                    "发起" if s.get("req") == "1" else "空闲",
                    "返回" if s.get("rsp") == "1" else "无",
                    "命中" if s.get("hit") == "1" else "未中",
                    "写回" if s.get("mem_w") == "1" else ("回填" if s.get("mem_v") == "1" else "无"),
                    f"路 {s.get('way', '0')}",
                ]
            )
            prev_state = st

    return tracks, event_rows[:30]
