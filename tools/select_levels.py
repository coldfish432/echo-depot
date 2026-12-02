"""从候选池挑选内置关卡，写入 levels/。

用法：python tools/select_levels.py <候选池目录>

每章按"规格 × 数量"从候选里挑：先去掉重复地图（含旋转/翻转），
再按难度（搜索状态数、最少拍数）均匀取分位，最后整章按难度排序。
最终的可解性/最少拍数由 Godot 里的 tests/test_project.gd 再验证一遍。
"""
import glob
import json
import math
import os
import sys

PLAN = [
    ("c1", "昨日之我", "Yesterday's Self", [("c1_easy", 2, "easiest"), ("c1", 4)]),
    ("c2", "搬运队", "Moving Crew", [("c2", 4), ("c2_three", 3)]),
    ("c3", "塌陷区", "Sinkholes", [("c3", 4), ("c3_two", 3)]),
    ("c4", "闸门", "Gatehouse", [("c4", 3), ("c4_two", 3), ("c4_pit", 2)]),
    ("c5", "双重回声", "Double Echo", [("c5_gate", 4), ("c5_gate_two", 2), ("c5_gate_pit", 2)]),
]

NAMES = {
    "c1": [("初次倒带", "First Rewind"), ("让一让", "Make Way"), ("等一拍", "Wait a Beat"),
           ("拐角", "Corner"), ("长廊", "Long Hall"), ("昨日重现", "Yesterday Again")],
    "c2": [("两只箱子", "Two Crates"), ("分工", "Division of Labor"), ("交接", "Handoff"),
           ("夹道", "Narrow Pass"), ("三只箱子", "Three Crates"), ("流水线", "Assembly Line"), ("满仓", "Full House")],
    "c3": [("填坑", "Fill the Hole"), ("垫脚石", "Stepping Stone"), ("取舍", "Trade-off"),
           ("缺口", "The Gap"), ("落差", "The Drop"), ("深坑", "Deep Pit"), ("塌陷", "Collapse")],
    "c4": [("撑门", "Hold the Door"), ("门后", "Behind the Gate"), ("守门人", "Gatekeeper"), ("换岗", "Shift Change"),
           ("门槛", "Threshold"), ("锁扣", "Latch"), ("闸口", "Sluice"), ("机关", "Mechanism")],
    "c5": [("三个我", "Three of Me"), ("合奏", "Ensemble"), ("轮班", "Rotation"), ("接力", "Relay"),
           ("叠影", "Overlap"), ("同步", "In Sync"), ("回响", "Reverberation"), ("回声仓库", "Echo Depot")],
}


def canonical(rows):
    grid = [list(r) for r in rows]
    keys = []
    for _ in range(4):
        keys.append("\n".join("".join(r) for r in grid))
        keys.append("\n".join("".join(reversed(r)) for r in grid))
        grid = [list(r) for r in zip(*grid[::-1])]
    return min(keys)


def difficulty(d):
    return math.log10(max(d["meta"]["states"], 1)) * 10 + d["par"] + d["solution"]["player"].count("W") * 0.5


def main():
    pool_dir = sys.argv[1]
    out_dir = os.path.join(os.path.dirname(__file__), "..", "levels")
    by_spec = {}
    seen = set()
    for f in sorted(glob.glob(os.path.join(pool_dir, "*.json"))):
        d = json.load(open(f, encoding="utf-8"))
        key = canonical(d["rows"])
        if key in seen:
            continue
        seen.add(key)
        by_spec.setdefault(d["meta"]["spec"], []).append(d)
    for f in glob.glob(os.path.join(out_dir, "*.json")):
        os.remove(f)
    chapters = []
    for cid, title, title_en, picks in PLAN:
        chosen = []
        for pick in picks:
            spec, n = pick[0], pick[1]
            easiest = len(pick) > 2 and pick[2] == "easiest"
            cands = sorted(by_spec.get(spec, []), key=difficulty)
            if len(cands) < n:
                raise SystemExit(f"{spec}: only {len(cands)} candidates, need {n}")
            # 均匀分位：避开最简单的一两个（多半太直白），也避开最难的极端值；
            # 教学关（easiest）直接取最简单的
            for i in range(n):
                q = (i + 1) / (n + 1)
                idx = i if easiest else min(len(cands) - 1, int(q * len(cands)))
                while cands[idx] in chosen:
                    idx = (idx + 1) % len(cands)
                chosen.append(cands[idx])
        chosen.sort(key=difficulty)
        files = []
        for i, d in enumerate(chosen):
            lid = f"{cid}_{i + 1:02d}"
            zh, en = NAMES[cid][i]
            level = {
                "format": 1, "id": lid, "title": zh, "title_en": en, "author": "Echo Depot",
                "echoes": d["echoes"], "tape": d["tape"], "rows": d["rows"], "par": d["par"],
                "verified": True, "solution": d["solution"],
            }
            if lid == "c1_01":
                # 第一关做教学关：录像带多留一格，让玩家亲手按 Tab 倒带
                level["tape"] = max(level["tape"], len(d["solution"]["tapes"][0]) + 1)
                level["tutorial"] = True
            fn = lid + ".json"
            with open(os.path.join(out_dir, fn), "w", encoding="utf-8", newline="\n") as fh:
                json.dump(level, fh, ensure_ascii=False, indent="\t")
                fh.write("\n")
            files.append(fn)
            print(f"{lid} {zh:6s} par={d['par']:2d} states={d['meta']['states']:6d} coop={d['meta']['coop']} tape={d['tape']} from {d['id']}")
        chapters.append({"id": cid, "title": title, "title_en": title_en, "levels": files})
    with open(os.path.join(out_dir, "chapters.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump({"chapters": chapters}, fh, ensure_ascii=False, indent="\t")
        fh.write("\n")


if __name__ == "__main__":
    main()
