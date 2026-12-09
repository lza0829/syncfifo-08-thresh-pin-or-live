"""Cross-policy gate for the runtime almost-full side-port trajectory.

Runs on the logs produced by scripts/run_thresh.sh (one policy per log) and
verifies the task's authority contract:

* the same 12 -> 14 side-port switch with the level parked at 13 produces a
  MID segment whose live and pin lamp vectors are exact complements;
* each sampled lamp is self-consistent with the effective threshold reported
  by the DUT (af >= af_authority);
* the switch-back to the old gear is stable (no X / no toggling);
* queue B (fixed side port) is never perturbed by queue A's switches;
* every switch edge is logged (THRESH_EDGE) and present in the VCD waveform
  as the af_edge marker / af_thresh signal;
* both policy runs print their own THRESH_POLICY_PASS banner with zero errors.

The module is stdlib-only so the API container and a bare host can both run it.
"""

from __future__ import annotations

import re
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
RUNS = ROOT / "data" / "runs"

POLICIES = ("live", "pin")
POLICY_MACRO = {"live": "", "pin": "-DTHRESH_POLICY_PIN"}

EDGE_RE = re.compile(
    r"THRESH_EDGE q=(?P<q>[AB]) eid=(?P<eid>\d+) t=(?P<t>\d+) "
    r"old=(?P<old>\d+) new=(?P<new>\d+) policy=(?P<pol>\w+)"
)
SAMPLE_RE = re.compile(
    r"THRESH_SAMPLE q=(?P<q>[AB]) phase=(?P<phase>\S+) tick=(?P<tick>\d+) "
    r"t=(?P<t>\d+) level=(?P<level>\d+) gear=(?P<gear>\d+) "
    r"eff=(?P<eff>\d+) lock=(?P<lock>\d+) af=(?P<af>[01x]) "
    r"edge=(?P<edge>[01x]) full=(?P<full>[01x]) empty=(?P<empty>[01x])"
)
PASS_RE = re.compile(
    r"THRESH_POLICY_PASS policy=(?P<pol>\w+) old=(?P<old>\d+) new=(?P<new>\d+) "
    r"mid_level=(?P<mid_level>\d+) mid_ticks=(?P<mid_ticks>\d+) "
    r"mid_vec=(?P<mid_vec>[01]+) back_vec=(?P<back_vec>[01]+) errors=(?P<errors>\d+)"
)
EDGE_COUNT_RE = re.compile(r"THRESH_EDGES count=(?P<n>\d+)")
FAIL_RE = re.compile(r"^FAIL\b", re.MULTILINE)

# Canonical trajectory gears used by tb_thresh_switch.v.
OLD_GEAR = 12
NEW_GEAR = 14
MID_LEVEL = 13
MID_TICKS = 8
BACK_TICKS = 5
SWEEP_TICKS = 3


@dataclass
class Sample:
    q: str
    phase: str
    tick: int
    t: int
    level: int
    gear: int
    eff: int
    lock: int
    af: str
    edge: str
    full: str
    empty: str


@dataclass
class PolicyTrace:
    policy: str
    log_path: Path
    text: str = ""
    samples: list[Sample] = field(default_factory=list)
    edges: list[dict[str, Any]] = field(default_factory=list)
    banner: dict[str, str] | None = None
    fail_lines: list[str] = field(default_factory=list)
    vcd_path: Path | None = None

    def phase_samples(self, q: str, phase: str) -> list[Sample]:
        rows = [s for s in self.samples if s.q == q and s.phase == phase]
        return sorted(rows, key=lambda s: s.tick)

    def af_vec(self, q: str, phase: str) -> str:
        return "".join(s.af for s in self.phase_samples(q, phase))


def _load_trace(policy: str) -> PolicyTrace:
    log_path = RUNS / f"thresh_{policy}.log"
    vcd_path = RUNS / f"thresh_{policy}.vcd"
    trace = PolicyTrace(policy=policy, log_path=log_path, vcd_path=vcd_path)
    if not log_path.is_file():
        return trace
    trace.text = log_path.read_text(encoding="utf-8", errors="replace")
    for m in SAMPLE_RE.finditer(trace.text):
        trace.samples.append(
            Sample(
                q=m.group("q"), phase=m.group("phase"), tick=int(m.group("tick")),
                t=int(m.group("t")), level=int(m.group("level")),
                gear=int(m.group("gear")), eff=int(m.group("eff")),
                lock=int(m.group("lock")), af=m.group("af"), edge=m.group("edge"),
                full=m.group("full"), empty=m.group("empty"),
            )
        )
    for m in EDGE_RE.finditer(trace.text):
        trace.edges.append(
            {"q": m.group("q"), "eid": int(m.group("eid")), "t": int(m.group("t")),
             "old": int(m.group("old")), "new": int(m.group("new")),
             "policy": m.group("pol")}
        )
    bm = PASS_RE.search(trace.text)
    if bm:
        trace.banner = bm.groupdict()
    trace.fail_lines = [ln for ln in trace.text.splitlines() if FAIL_RE.search(ln)]
    return trace


def run_traces(timeout: int = 240) -> tuple[bool, str]:
    """Run both policy traces via the repo script (used by the API action)."""
    proc = subprocess.run(
        ["sh", str(ROOT / "scripts" / "run_thresh_both.sh")],
        cwd=str(ROOT), capture_output=True, text=True, timeout=timeout,
    )
    text = ((proc.stdout or "") + "\n" + (proc.stderr or "")).strip()
    return proc.returncode == 0, text


def _check(name: str, ok: bool, detail: str) -> dict[str, Any]:
    return {"id": name, "label": name, "ok": bool(ok), "detail": detail}


def evaluate() -> dict[str, Any]:
    traces = {p: _load_trace(p) for p in POLICIES}
    checks: list[dict[str, Any]] = []

    live = traces["live"]
    pin = traces["pin"]

    # 1) Artifacts and per-policy pass banners.
    for tr in (live, pin):
        if not tr.log_path.is_file():
            checks.append(_check(f"{tr.policy} 轨迹日志存在", False, f"缺少 {tr.log_path.relative_to(ROOT)}，请先跑改阈轨迹"))
            continue
        if tr.fail_lines:
            checks.append(_check(f"{tr.policy} 测试台自检零失败", False,
                                 "；".join(tr.fail_lines[:3])[:300]))
        elif tr.banner and tr.banner.get("errors") == "0" and tr.banner.get("pol") == tr.policy:
            checks.append(_check(f"{tr.policy} 测试台横幅通过", True,
                                 f"THRESH_POLICY_PASS policy={tr.policy} mid_vec={tr.banner['mid_vec']}"))
        else:
            checks.append(_check(f"{tr.policy} 测试台横幅通过", False,
                                 "未找到 errors=0 的 THRESH_POLICY_PASS 横幅"))
        if tr.vcd_path and tr.vcd_path.is_file() and tr.vcd_path.stat().st_size > 0:
            vcd_text = tr.vcd_path.read_text(encoding="utf-8", errors="replace")
            has_gear = "af_thresh_A" in vcd_text
            has_edge = "af_edge_A" in vcd_text
            checks.append(_check(f"{tr.policy} 波形含改沿标记", has_gear and has_edge,
                                  f"{tr.vcd_path.name} 含 af_thresh_A={'是' if has_gear else '否'}、"
                                  f"af_edge_A={'是' if has_edge else '否'}"))
        else:
            checks.append(_check(f"{tr.policy} 波形含改沿标记", False, "缺少非空 VCD 波形"))

    # 2) Edge markers on A: four switches with the exact gear sequence.
    expected_edges = [(1, OLD_GEAR, NEW_GEAR), (2, NEW_GEAR, OLD_GEAR),
                      (3, OLD_GEAR, NEW_GEAR), (4, NEW_GEAR, OLD_GEAR)]
    for tr in (live, pin):
        got = [(e["eid"], e["old"], e["new"]) for e in tr.edges if e["q"] == "A"]
        ok = got == expected_edges
        count_m = EDGE_COUNT_RE.search(tr.text)
        count_ok = bool(count_m and int(count_m.group("n")) == len(expected_edges))
        checks.append(_check(f"{tr.policy} 改侧口沿已逐条标出", ok and count_ok,
                             "期望 eid/old/new=" + ",".join(f"{e}:{o}->{n}" for e, o, n in expected_edges)
                             + f"；实测 {got}；THRESH_EDGES={count_m.group('n') if count_m else '无'}"))

    # 3) Canonical MID segment: authority self-consistency + cross-policy complement.
    mid_vectors: dict[str, str] = {}
    for tr in (live, pin):
        rows = tr.phase_samples("A", "MID")
        vec = tr.af_vec("A", "MID")
        mid_vectors[tr.policy] = vec
        self_consistent = all(
            s.af in ("0", "1") and int(s.af) == (1 if s.level >= s.eff else 0)
            and s.phase == "MID" for s in rows
        ) and len(rows) == MID_TICKS
        banner_vec = tr.banner["mid_vec"] if tr.banner else ""
        checks.append(_check(f"{tr.policy} 中段灯与权威阈值自洽（{MID_TICKS} 拍）",
                             self_consistent and vec == banner_vec and len(vec) == MID_TICKS,
                             f"mid_vec={vec} eff 序列={[s.eff for s in rows]}"))

    if len(mid_vectors.get("live", "")) == MID_TICKS and len(mid_vectors.get("pin", "")) == MID_TICKS:
        lv, pv = mid_vectors["live"], mid_vectors["pin"]
        complement = all(a != b for a, b in zip(lv, pv))
        expected_live = "".join("0" if MID_LEVEL < NEW_GEAR else "1" for _ in range(MID_TICKS))
        expected_pin = "".join("1" if MID_LEVEL >= OLD_GEAR else "0" for _ in range(MID_TICKS))
        polarity_ok = (lv == expected_live and pv == expected_pin)
        checks.append(_check("两档中段灯态逐拍相反（权威翻面整段对调）",
                             complement and polarity_ok,
                             f"live={lv}（新阈 {NEW_GEAR}，水位 {MID_LEVEL}，期望全灭）；"
                             f"pin={pv}（钉旧阈 {OLD_GEAR}，期望全亮）；逐拍互补={complement}"))
    else:
        checks.append(_check("两档中段灯态逐拍相反（权威翻面整段对调）", False,
                             f"中段向量长度不足：live={mid_vectors.get('live')!r} pin={mid_vectors.get('pin')!r}"))

    # 4) Switch-back discipline: both policies return to a stable on state.
    back_vectors: dict[str, str] = {}
    for tr in (live, pin):
        rows = tr.phase_samples("A", "BACK")
        vec = tr.af_vec("A", "BACK")
        back_vectors[tr.policy] = vec
        stable_on = len(rows) == BACK_TICKS and set(vec) == {"1"} and all(s.af != "x" for s in rows)
        banner_back = tr.banner["back_vec"] if tr.banner else ""
        checks.append(_check(f"{tr.policy} 改回旧阈后灯态稳定不抖",
                             stable_on and vec == banner_back,
                             f"back_vec={vec}（{BACK_TICKS} 拍应全亮且无跳变）"))

    # 5) Extra sweep discipline (12->14->12 toggles).
    for tr, hi_expected in ((live, "0" * SWEEP_TICKS), (pin, "1" * SWEEP_TICKS)):
        hi = tr.af_vec("A", "SWEEP_HI")
        lo = tr.af_vec("A", "SWEEP_LO")
        ok = hi == hi_expected and lo == "1" * SWEEP_TICKS
        checks.append(_check(f"{tr.policy} 来回跳档无 X/乱抖", ok,
                             f"SWEEP_HI={hi}（期望 {hi_expected}） SWEEP_LO={lo}（期望 {'1' * SWEEP_TICKS}）"))

    # 6) Queue B isolation: fixed gear 12 everywhere, lamp truth, no edge.
    for tr in (live, pin):
        b_rows = [s for s in tr.samples if s.q == "B"]
        bad = [s for s in b_rows
               if s.gear != OLD_GEAR or s.eff != OLD_GEAR or s.lock != OLD_GEAR
               or s.edge != "0" or s.af in ("x",)
               or int(s.af) != (1 if s.level >= OLD_GEAR else 0)]
        b_edges = [e for e in tr.edges if e["q"] == "B"]
        checks.append(_check(f"{tr.policy} 乙队列不被甲改阈串动",
                             bool(b_rows) and not bad and not b_edges,
                             f"B 样本 {len(b_rows)} 拍；异常 {len(bad)} 条；B 改沿记录 {len(b_edges)} 条；"
                             f"gear/eff/lock 全程={OLD_GEAR}"))

    ok = all(c["ok"] for c in checks)

    # ---- UI / report payload -------------------------------------------
    mid_rows: list[list[Any]] = []
    lv_rows = {s.tick: s for s in live.phase_samples("A", "MID")}
    pv_rows = {s.tick: s for s in pin.phase_samples("A", "MID")}
    for k in range(MID_TICKS):
        ls = lv_rows.get(k)
        ps = pv_rows.get(k)
        level = ls.level if ls else (ps.level if ps else MID_LEVEL)
        mid_rows.append([
            k + 1,
            level,
            f"{OLD_GEAR}→{NEW_GEAR}（停档）",
            (ls.af if ls else "—"),
            (ps.af if ps else "—"),
            "改沿后第 %d 拍" % (k + 1),
        ])

    policy_table = {
        "title": "双档权威对照（同一条 12→14、停 13 轨迹）",
        "headers": ["权威档", "选择方式", "中段向量（改后停 13）", "改回旧阈后", "裁决"],
        "rows": [
            ["直播 thresh_live（默认）", "不带宏 / -DTHRESH_POLICY_LIVE",
             mid_vectors.get("live", "—"), back_vectors.get("live", "—"),
             "跟新阈：中段全灭" if mid_vectors.get("live") == "0" * MID_TICKS else "异常"],
            ["钉锁 thresh_pin", "-DTHRESH_POLICY_PIN",
             mid_vectors.get("pin", "—"), back_vectors.get("pin", "—"),
             "钉旧阈：中段全亮" if mid_vectors.get("pin") == "1" * MID_TICKS else "异常"],
        ],
    }
    clause_table = {
        "title": "逐项核对（灯位 / 刻度 / 总评一致、沿标记、隔离、无锁存由综合门禁联查）",
        "headers": ["核对项", "结果", "证据"],
        "rows": [[c["label"], "过" if c["ok"] else "否", c["detail"]] for c in checks],
    }

    lines = [
        f"同一条轨迹：旧阈 {OLD_GEAR} 冲将满 → 侧口改到 {NEW_GEAR} → 水位停在两阈之间 {MID_LEVEL}（{MID_TICKS} 拍）。",
        f"直播档中段将满灯向量 live={mid_vectors.get('live', '—')}（跟新阈，灭）；"
        f"钉锁档 pin={mid_vectors.get('pin', '—')}（认复位旧阈，亮）；两档逐拍相反。",
        "改回旧阈后两档灯态均稳定回到亮，无 X、无跳变；乙队列（固定 12 档）全程灯位与改沿不受甲影响。",
        "改侧口沿在日志有 THRESH_EDGE 标记，在 VCD 波形有 af_edge/af_thresh 信号可标。",
    ]

    report_parts = [
        "改阈权威双档裁决报告",
        f"live mid_vec={mid_vectors.get('live', '—')} back_vec={back_vectors.get('live', '—')}",
        f"pin  mid_vec={mid_vectors.get('pin', '—')} back_vec={back_vectors.get('pin', '—')}",
        "核对项：",
    ]
    report_parts += [f"  [{'过' if c['ok'] else '否'}] {c['label']} — {c['detail']}" for c in checks]
    report_parts.append("总评：通过" if ok else "总评：未通过")
    report = "\n".join(report_parts)

    return {
        "title": "改阈权威",
        "summary": "直播/钉锁双档中段灯态整段对调，改回不抖，乙队列不串动，改沿可标"
                   if ok else "改阈权威轨迹存在未过项，见核对表",
        "lines": lines,
        "table": {
            "headers": ["拍", "水位", "侧口档位", "直播将满", "钉锁将满", "波形位置"],
            "rows": mid_rows,
        },
        "tables": [policy_table, clause_table],
        "report": report,
        "ok": ok,
        "checks": checks,
        "mid_vectors": mid_vectors,
        "back_vectors": back_vectors,
    }


def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    if "--run" in argv:
        ok_run, log = run_traces()
        if not ok_run:
            print(log)
            print("THRESH_GATE_RUN_FAIL", file=sys.stderr)
            return 1
    view = evaluate()
    print(view["report"])
    return 0 if view["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
