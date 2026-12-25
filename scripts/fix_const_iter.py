#!/usr/bin/env python3
"""修 const 上下文含 I18n.t 的编译错:对报错行,去掉其所在 const 构造的 const。

用法:py scripts/fix_const_iter.py <dart文件> <行号1> <行号2> ...
"""

import io
import re
import sys

p = sys.argv[1]
errs = sorted(set(int(x) for x in sys.argv[2:]))
lines = io.open(p, encoding="utf-8").read().split("\n")
changed = set()

for e in errs:
    i = e - 1
    if i >= len(lines):
        continue
    if "const" in lines[i] and "I18n.t" in lines[i]:
        lines[i] = re.sub(r"\bconst ", "", lines[i])
        changed.add(i + 1)
        continue
    j = i
    while j >= 0 and i - j < 12:
        if re.search(r"\bconst [A-Z\[]", lines[j]):
            block = "\n".join(lines[j : e + 1])
            if "I18n.t" in block:
                lines[j] = re.sub(r"\bconst ", "", lines[j], count=1)
                changed.add(j + 1)
            break
        j -= 1

io.open(p, "w", encoding="utf-8", newline="\n").write("\n".join(lines))
print(f"{p}: fixed at {sorted(changed)}")
