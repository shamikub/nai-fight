#!/usr/bin/env bash
# 道具開和關各跑一輪，八隻電腦互打，列出勝率變動和撿到道具那方的回合勝率。
#   GODOT=/path/to/godot tests/bench_items.sh [每組幾局，預設 20] [同時幾個行程，預設核心數減 2] [難度]
# 調數值時設 ONLY_ON=1 只跑道具開的那輪，快一半。
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
GAMES=${1:-20}
JOBS=${2:-$(( $(nproc) > 3 ? $(nproc) - 2 : 1 ))}
LEVEL=${3:-hard}
out=$(mktemp -d)
trap 'rm -r "$out"' EXIT
for on in $([ -n "${ONLY_ON:-}" ] && echo 1 || echo 0 1); do for ((k = 0; k < JOBS; k++)); do echo "$on $k"; done; done |
	OUT=$out xargs -P "$JOBS" -L 1 sh -c '"$0" --headless --path . --script tests/bench_items.gd -- "$4" "$5" "$1" "$2" "$3" >"$OUT/$4-$5" 2>&1' "$G" "$JOBS" "$GAMES" "$LEVEL"
python3 - "$out" <<'PY'
import glob, json, sys
from collections import defaultdict
NAMES = {"xiao": "小奶蛙", "wa": "奶蛙", "dan": "奶蛋", "shu": "奶鼠", "ba": "奶霸", "shi": "奶屎", "gema": "奶格瑪", "dou": "奶豆"}
total = []
for on in "01":
    t = {"chars": defaultdict(lambda: [0, 0]), "kinds": defaultdict(lambda: [0] * 7), "rounds": [0, 0, 0], "stuck": 0}
    for path in glob.glob(f"{sys.argv[1]}/{on}-*"):
        text = open(path).read()
        rows = [l for l in text.splitlines() if l.startswith("DATA ")]
        if len(rows) != 1 or "SCRIPT ERROR" in text:
            sys.exit(text)
        d = json.loads(rows[0][5:])
        for part in ("chars", "kinds"):
            for k, v in d[part].items():
                t[part][k] = [a + b for a, b in zip(t[part][k], v)]
        t["rounds"] = [a + b for a, b in zip(t["rounds"], d["rounds"])]
        t["stuck"] += d["stuck"]
    total.append(t)
off, on = total
print(f"{sum(v[1] for v in on['chars'].values()) // 2} 場（道具開、關各一輪），打不完的局 {off['stuck'] + on['stuck']}")
if off["rounds"][0]:
    print("角色勝率：關 → 開（變動）")
for c, name in NAMES.items() if off["rounds"][0] else ():
    a, b = (100 * t["chars"][c][0] / t["chars"][c][1] for t in total)
    print(f"  {name}\t{a:.1f}% → {b:.1f}%\t({b - a:+.1f})")
print("撿到道具的人贏下那回合：")
s = [0] * 7
for k, v in on["kinds"].items():
    s = [a + b for a, b in zip(s, v)]
    print(f"  {k}\t{100 * v[0] / max(v[1], 1):.1f}%（{v[1]} 次）\t出現 {v[2]}，被撿走 {100 * v[3] / max(v[2], 1):.0f}%，撿到時血量領先 {100 * v[4] / max(v[3], 1):.0f}%，沒領先時勝率 {100 * v[5] / max(v[6], 1):.1f}%")
print(f"  合計\t{100 * s[0] / max(s[1], 1):.1f}%")
for label, t in (("關", off), ("開", on)):
    r = t["rounds"]
    if not r[0]:
        continue
    print(f"道具{label}：{r[0]} 回合，有人撿到 {100 * r[1] / r[0]:.0f}%，時間到 {100 * r[2] / r[0]:.1f}%")
PY
