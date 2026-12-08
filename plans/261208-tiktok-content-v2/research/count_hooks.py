import re
import sys

LIMIT = 12
BANNED = re.compile(r"\bstep\s*\d|\bapp\b|\bdownload\b", re.I)

text = open(sys.argv[1], encoding="utf-8").read().split("## Đếm từ")[0]
counts, bad, name = {}, 0, None
for line in text.splitlines():
    if line.startswith("## "):
        name = line[3:].split()[0]
        counts[name] = []
        continue
    m = re.match(r"\d+\. \[(\w+)\] (.+)", line)
    if m and name:
        hook = m.group(2).strip()
        n = len(hook.split())
        flag = "" if n < LIMIT and not BANNED.search(hook) else "  <-- FAIL"
        bad += bool(flag)
        counts[name].append(n)
        print(f"{name} {len(counts[name]):>2} words={n:>2} {hook}{flag}")
for k, v in counts.items():
    print(f"{k}: {len(v)} hooks, max words {max(v)}")
print("FAIL" if bad or any(len(v) != 10 for v in counts.values()) else "ALL OK (10 per template, each < 12 words)")
