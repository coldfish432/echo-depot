"""从分类结果挑选内置关卡，写入 levels/。

用法：
  1. Godot 跑 tools/classify_levels.gd，把 levels/ 和 tools/level_pool/ 重算并分类成若干 JSON
  2. python tools/select_levels.py <输出 levels 目录> <分类.json>...

章节顺序：昨日之我 → 塌陷区（坑）→ 闸门 → 搬运队（多箱）→ 双重回声 → 挑战。
前五章每关最多两种元素，元素不早于它的章节出现，每关都带本章的新元素；
第六章是挑战：三种以上元素，关卡更多，优先大地图。
每章先放只含本章元素的关，再放组合关；组内按难度（最少拍数 + 搜索状态数）均匀取分位并排序。
第一章保留现有的六关（1-1 是教学关）。第 2–5 章的第一关是手做的教学关（cN_00.json），保留不动、放在最前。塌陷区先教推箱填坑，约一半的关最优解要让回声跳坑。最终由 tests/test_project.gd 再验证一遍。
"""
import glob
import json
import math
import os
import sys

CHAPTERS = [
    {"id": "c1", "title": "昨日之我", "title_en": "Yesterday's Self", "new": None, "count": 6},
    {"id": "c2", "title": "塌陷区", "title_en": "Sinkholes", "new": "pit", "count": 7},
    {"id": "c3", "title": "闸门", "title_en": "Gatehouse", "new": "gate", "count": 8},
    {"id": "c4", "title": "搬运队", "title_en": "Moving Crew", "new": "multi", "count": 8},
    {"id": "c5", "title": "双重回声", "title_en": "Double Echo", "new": "echo2", "count": 8},
    {"id": "c6", "title": "挑战", "title_en": "Challenge", "new": None, "count": 12, "challenge": True},
]
INTRO = {"pit": 1, "gate": 2, "multi": 3, "echo2": 4}

NAMES = {
    "c2": [("填坑", "Fill the Hole"), ("垫脚石", "Stepping Stone"), ("取舍", "Trade-off"), ("缺口", "The Gap"),
           ("落差", "The Drop"), ("深坑", "Deep Pit"), ("塌陷", "Collapse")],
    "c3": [("撑门", "Hold the Door"), ("门后", "Behind the Gate"), ("守门人", "Gatekeeper"), ("换岗", "Shift Change"),
           ("门槛", "Threshold"), ("门闩", "Latch"), ("水闸", "Sluice"), ("机关", "Mechanism")],
    "c4": [("两只箱子", "Two Crates"), ("分工", "Division of Labor"), ("交接", "Handoff"), ("夹道", "Narrow Pass"),
           ("三只箱子", "Three Crates"), ("流水线", "Assembly Line"), ("满仓", "Full House"), ("搬家", "Moving Day")],
    "c5": [("三个我", "Three of Me"), ("合奏", "Ensemble"), ("轮班", "Rotation"), ("接力", "Relay"),
           ("重影", "Overlap"), ("同步", "In Sync"), ("回响", "Reverberation"), ("回声仓库", "Echo Depot")],
    "c6": [("总装车间", "Final Assembly"), ("大仓库", "Big Warehouse"), ("迷宫", "Labyrinth"), ("连环锁", "Chain Lock"),
           ("深井", "Deep Well"), ("夜班", "Night Shift"), ("满载", "Full Load"), ("交响", "Symphony"),
           ("枢纽", "Hub"), ("终点站", "Terminus"), ("全员出动", "All Hands"), ("最后一班", "Last Shift")],
}


def variants(rows):
    """地图的 8 种旋转/翻转，用来去重"""
    g = [list(r) for r in rows]
    out = []
    for _ in range(4):
        g = [list(r) for r in zip(*g[::-1])]
        out.append("\n".join("".join(r) for r in g))
        out.append("\n".join("".join(r[::-1]) for r in g))
    return out


def score(r):
    return r["beats"] + 4.0 * math.log10(max(r["states"], 1))


def chapter_of(el):
    if not el:
        return 0
    if len(el) >= 3:
        return 5
    return max(INTRO[e] for e in el)


def spread(cands, n):
    """按难度均匀取 n 个"""
    cands = sorted(cands, key=score)
    if len(cands) <= n:
        return cands
    idx = sorted({round(i * (len(cands) - 1) / max(n - 1, 1)) for i in range(n)})
    while len(idx) < n:
        idx = sorted(set(idx) | {next(i for i in range(len(cands)) if i not in idx)})
    return [cands[i] for i in idx]


def main():
    out_dir = sys.argv[1]
    rows = []
    for f in sys.argv[2:]:
        rows += json.load(open(f, encoding="utf-8"))
    seen = set()
    usable = [[] for _ in CHAPTERS]
    builtin_c1 = []
    # 内置关卡优先，这样同一张图保留原来的数据
    rows.sort(key=lambda r: 0 if "/levels/" in r["file"] else 1)
    for r in rows:
        if r["file"].endswith("/levels/" + os.path.basename(r["file"])) and os.path.basename(r["file"]).startswith("c1_") and not r["elements"]:
            builtin_c1.append(r)
        keys = variants(r["rows"])
        if any(k in seen for k in keys):
            continue
        seen.update(keys)
        if not (r["ok"] and r["fewer_ok"] and r["coop"] >= 1 and r["ratio"] >= 0.5):
            continue
        if r["beats"] < 6 or r["beats"] > 40:
            continue
        # 求解太重的不要：游戏里的提示要从起点在后台搜得完
        if r["states"] > 300000:
            continue
        usable[chapter_of(r["elements"])].append(r)

    for f in glob.glob(os.path.join(out_dir, "c*_*.json")):
        if not f.endswith("_00.json"):
            os.remove(f)
    chapters_json = []
    for ci, ch in enumerate(CHAPTERS):
        if ci == 0:
            picked = sorted(builtin_c1, key=lambda r: os.path.basename(r["file"]))[: ch["count"]]
        elif ch.get("challenge"):
            # 挑战：优先大地图，再按难度排
            big = sorted(usable[ci], key=lambda r: -(r["w"] * r["h"]))[: ch["count"] * 2]
            picked = sorted(spread(big, ch["count"]), key=score)
        else:
            new = ch["new"]
            mine = [r for r in usable[ci] if new in r["elements"]]
            single = [r for r in mine if len(r["elements"]) == 1]
            combo = [r for r in mine if len(r["elements"]) == 2]
            # 一半只含本章元素、一半组合；组合关不够时用单元素关补
            n_single = min(len(single), max((ch["count"] + 1) // 2, ch["count"] - len(combo)))
            if new == "pit":
                # 塌陷区：先教推箱填坑，再教回声跳坑垫路（约一半的关最优解要用到）
                jump = [r for r in single if r.get("jumps", 0) > 0]
                plain = [r for r in single if r.get("jumps", 0) == 0]
                n_jump = min(len(jump), n_single // 2)
                pj = sorted(spread(jump, n_jump), key=score)
                pp = sorted(spread(plain, n_single - n_jump), key=score)
                a = sorted(pp[1:] + pj, key=score)
                a = pp[:1] + a
            else:
                a = sorted(spread(single, n_single), key=score)
            b = sorted(spread(combo, ch["count"] - n_single), key=score)
            picked = a + b
        if len(picked) < ch["count"]:
            print(f"warning: {ch['id']} has only {len(picked)} levels")
        files = []
        for i, r in enumerate(picked):
            lid = "%s_%02d" % (ch["id"], i + 1)
            if ci == 0:
                zh, en = r["title"], r["title_en"]
            else:
                zh, en = NAMES[ch["id"]][i]
            level = {
                "format": 1, "id": lid, "title": zh, "title_en": en, "author": "Echo Depot",
                "echoes": r["echoes"], "rows": r["rows"], "par": r["beats"],
                "verified": True, "solution": r["solution"],
            }
            if r.get("tutorial"):
                level["tutorial"] = True
            fn = lid + ".json"
            with open(os.path.join(out_dir, fn), "w", encoding="utf-8", newline="\n") as fh:
                json.dump(level, fh, ensure_ascii=False, indent="\t")
                fh.write("\n")
            files.append(fn)
            print(f"{lid} {'+'.join(r['elements']) or '-':18s} jump={r.get('jumps', 0)} {r['w']}x{r['h']} par={r['beats']:2d} states={r['states']:6d} coop={r['coop']} from {os.path.basename(r['file'])}")
        tut = ch["id"] + "_00.json"
        if os.path.exists(os.path.join(out_dir, tut)):
            files.insert(0, tut)
        entry = {"id": ch["id"], "title": ch["title"], "title_en": ch["title_en"], "levels": files}
        if ch.get("challenge"):
            entry["challenge"] = True
        chapters_json.append(entry)
    with open(os.path.join(out_dir, "chapters.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump({"chapters": chapters_json}, fh, ensure_ascii=False, indent="\t")
        fh.write("\n")


if __name__ == "__main__":
    main()
