#!/usr/bin/env python3
"""移动端 i18n 批量替换工具(全量双语批,2026-12-25)。

用法:
  py scripts/i18n_page.py extract <dart文件>              # 列出中文文案
  py scripts/i18n_page.py apply  <dart文件> <映射py文件>   # 按映射替换

映射 py 文件形如:
  MAP = {
    "设置": "settings.title",
    ...
  }

替换规则:
  '文案'  ->  I18n.t('key')(自动去掉直接包裹的 const Text / const Padding,
           I18n.t 非 const)。仅处理单引号字面量精确匹配。
"""

import io
import os
import re
import sys


def extract(path: str) -> None:
    s = io.open(path, encoding="utf-8").read()
    seen = {}
    for m in re.finditer(r"'([^'\n]*)'", s):
        v = m.group(1)
        if re.search(r"[\u4e00-\u9fff]", v) and v not in seen:
            seen[v] = s[: m.start()].count("\n") + 1
    for v, line in sorted(seen.items(), key=lambda kv: kv[1]):
        print(f"L{line}: {v}")


def apply(path: str, map_path: str) -> None:
    ns: dict = {}
    exec(io.open(map_path, encoding="utf-8").read(), ns)
    mapping = ns["MAP"]
    abs_p = os.path.abspath(path)
    lib_root = abs_p.split(os.sep + "lib" + os.sep)[0]
    i18n_path = os.path.join(lib_root, "lib", "i18n.dart")
    i18n_s = io.open(i18n_path, encoding="utf-8").read()

    # 词典同步:DICT 里的新键批量插到 i18n.dart 的 _dict 闭合前
    dict_new = ns.get("DICT", {})
    added = 0
    block_lines = []
    for key, (zh, en) in dict_new.items():
        if f"'{key}':" not in i18n_s:
            en_esc = en.replace("'", "\\'")
            zh_esc = zh.replace("'", "\\'")
            block_lines.append(f"    '{key}': (zh: '{zh_esc}', en: '{en_esc}'),")
            added += 1
    if block_lines:
        i18n_s = i18n_s.replace("  };", "\n".join(block_lines) + "\n  };", 1)
        io.open(i18n_path, "w", encoding="utf-8", newline="\n").write(i18n_s)

    s = io.open(path, encoding="utf-8").read()
    miss = []
    imp = "import '../i18n.dart';"
    if imp not in s:
        lines = s.split("\n")
        last = max(i for i, l in enumerate(lines) if l.startswith("import "))
        lines.insert(last + 1, imp)
        s = "\n".join(lines)
    for zh, key in mapping.items():
        lit = "'" + zh + "'"
        if lit not in s:
            miss.append(zh)
            continue
        if key.startswith("@"):
            # 自定义 Dart 表达式(插值文案:用 replaceFirst 传参)
            s = s.replace(lit, key[1:])
        else:
            s = s.replace(lit, f"I18n.t('{key}')")
    # I18n.t 非 const:去掉直接包裹它的 const Text(允许空白/换行分隔)
    s = re.sub(r"const (?=Text\(\s*I18n\.t\()", "", s)
    io.open(path, "w", encoding="utf-8", newline="\n").write(s)
    print(f"applied {len(mapping) - len(miss)}/{len(mapping)} to {path}; "
          f"dict +{added}")
    for zh in miss:
        print(f"  MISS(未在文件中找到,人工检查): {zh}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    if sys.argv[1] == "extract":
        extract(sys.argv[2])
    elif sys.argv[1] == "apply":
        apply(sys.argv[2], sys.argv[3])
    else:
        print(__doc__)
        sys.exit(1)
    assert os.path.exists(sys.argv[2])
