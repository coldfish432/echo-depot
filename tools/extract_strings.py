"""列出源码里所有含中文的字符串字面量（去掉注释），用于维护 i18n/en.gd。

用法：python tools/extract_strings.py [--missing]
  --missing  只列出 en.gd 里还没有翻译的
"""
import glob
import io
import re
import sys

CJK = re.compile(r"[一-鿿　-〿＀-￯]")
STR = re.compile(r'"((?:[^"\\]|\\.)*)"')
SKIP = ("tests", "tools", "i18n")


def strip_comment(line):
    out = []
    quote = None
    prev = ""
    for ch in line:
        if quote:
            out.append(ch)
            if ch == quote and prev != "\\":
                quote = None
        elif ch in "\"'":
            quote = ch
            out.append(ch)
        elif ch == "#":
            break
        else:
            out.append(ch)
        prev = ch
    return "".join(out)


def collect():
    found = set()
    for f in glob.glob("**/*.gd", recursive=True):
        if f.replace("\\", "/").startswith(SKIP):
            continue
        for line in open(f, encoding="utf-8"):
            for m in STR.finditer(strip_comment(line)):
                s = m.group(1)
                if CJK.search(s):
                    found.add(s)
    return found


def main():
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8")
    found = collect()
    if "--missing" in sys.argv:
        table = open("i18n/en.gd", encoding="utf-8").read()
        found = {s for s in found if f'"{s}":' not in table}
    for s in sorted(found):
        print(s)
    print(len(found), file=sys.stderr)


if __name__ == "__main__":
    main()
