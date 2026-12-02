"""合并"自动生成"的关卡库 levels/library.json。

用法：python tools/build_library.py <输出 json> <输入>...
  输入可以是 classify_levels.gd 的分类结果（JSON 数组），也可以是 tools/make_library.gd 写出的单关 JSON 所在目录。
去掉和内置章节重复（含旋转/翻转）的地图；按元素组合 + 大小分桶，每桶最多 MAX_PER 张，按难度均匀取。
最终由 tests/test_library.gd 逐张回放验证。
"""
import glob
import json
import math
import os
import sys

MAX_PER = 12
SMALL_AREA, MEDIUM_AREA = 16, 30


def variants(rows):
    g = [list(r) for r in rows]
    out = []
    for _ in range(4):
        g = [list(r) for r in zip(*g[::-1])]
        out.append("\n".join("".join(r) for r in g))
        out.append("\n".join("".join(r[::-1]) for r in g))
    return out


def size_of(rows):
    area = (max(len(r) for r in rows) - 2) * (len(rows) - 2)
    return 0 if area <= SMALL_AREA else 1 if area <= MEDIUM_AREA else 2


def main():
    out = sys.argv[1]
    entries = []
    for src in sys.argv[2:]:
        if os.path.isdir(src):
            for f in glob.glob(os.path.join(src, "*.json")):
                d = json.load(open(f, encoding="utf-8"))
                entries.append({"rows": d["rows"], "echoes": d["echoes"], "par": d["par"], "solution": d["solution"],
                                "elements": d["elements"], "states": 0})
        else:
            for r in json.load(open(src, encoding="utf-8")):
                if not (r["ok"] and r["fewer_ok"] and r["coop"] >= 1 and r["ratio"] >= 0.4):
                    continue
                entries.append({"rows": r["rows"], "echoes": r["echoes"], "par": r["beats"], "solution": r["solution"],
                                "elements": r["elements"], "states": r["states"]})
    seen = set()
    for f in glob.glob("levels/c*_*.json"):
        seen.update(variants(json.load(open(f, encoding="utf-8"))["rows"]))
    buckets = {}
    for e in entries:
        if e["par"] < 6:
            continue
        keys = variants(e["rows"])
        if any(k + "|%d" % e["echoes"] in seen or k in seen for k in keys):
            continue
        seen.update(k + "|%d" % e["echoes"] for k in keys)
        e["size"] = size_of(e["rows"])
        buckets.setdefault(("+".join(e["elements"]), e["size"]), []).append(e)
    levels = []
    for key in sorted(buckets):
        b = sorted(buckets[key], key=lambda e: e["par"] + 4 * math.log10(max(e["states"], 1)))
        if len(b) > MAX_PER:
            idx = sorted({round(i * (len(b) - 1) / (MAX_PER - 1)) for i in range(MAX_PER)})
            b = [b[i] for i in idx]
        print(f"{key[0] or '-':24s} size={key[1]}  {len(b)}")
        for e in b:
            e.pop("states")
            levels.append(e)
    with open(out, "w", encoding="utf-8", newline="\n") as fh:
        json.dump({"levels": levels}, fh, ensure_ascii=False, separators=(",", ":"))
        fh.write("\n")
    print(len(levels), "levels")


if __name__ == "__main__":
    main()
